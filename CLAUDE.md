# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What Arrolio is

Arrolio is the middle layer of a three-library stack for paged-media PDF generation in pure Ruby:

- **`eikogram-pdf`** (sibling gem, `eikogram/eikogram-pdf-ruby`, `Eikogram::Pdf` — formerly `pdfrb`) — pure-Ruby PDF byte format (streams, fonts, xref, encryption) with its own Context architecture. No layout knowledge.
- **`arrolio`** (this gem) — FOP-like paged layout: page templates, threaded flows, line/page breaking, tables, lists, SVG, page-model selection, running headers/footers. **Flavor-agnostic**: the gem knows nothing about any specific document format.
- **`loom`** (separate gem, not yet built) — multi-target layout compiler (DSL → Arrolio IR, CSS, XSL-FO, IDML).

Arrolio deliberately does NOT own: PDF byte format (eikogram-pdf), DSL authoring (Loom), multi-target compilation (Loom), the semantic content model (`metanorma-document` and friends — Arrolio defines a *contract*, not a parser), or **any flavor-specific artifact** (no OIML/ISO/IEC/BSI code, data, XSL, or YAML inside the gem).

Floors (owner decision, 2026-12-25; fontisan 0.4.67 2026-12-26): Ruby >= 3.4, eikogram-pdf >= 0.8.15, fontisan >= 0.4.67, fontist ~> 3.0, leptris >= 1.10.12.0, mml >= 2.4.20, moxml >= 0.6.72 (lutaml 0.12 underneath), parsanol >= 1.8.21.2, rexml >= 3.4.5, rb_sys ~> 0.9.130. Every one of these floors is Ractor-safe — that is why they are floors. XML goes through moxml over the leptris adapter (the Rust XML engine) — never nokogiri (`scripts/xsl_to_config.rb` parses the XSL with `Moxml.parse(..., adapter: :leptris)`); nokogiri is not a dependency.

## The flavor-encapsulation invariant (non-negotiable)

**Flavors live OUTSIDE the gem.** A flavor is a directory containing XSL-derived YAML configuration (and the upstream XSL itself). The gem ships zero flavor artifacts:

- `lib/` contains no flavor-named files (`oiml`, `iso`, `iec`, `bsi`, …).
- `lib/arrolio.rb` has no flavor autoloads and no flavor-specific Ruby anywhere.
- `lib/arrolio/generic_adapter.rb` has zero hardcoded XML element names outside a clearly-labelled `DEFAULT_SELECTORS` constant (Metanorma standoc convention).
- `lib/arrolio/renderer/pdf.rb` reads header/footer and cover-logo values from `layout_spec.yml`, not hardcoded constants (the only literals are engine-safe fallback defaults).
- `lib/arrolio/content/document.rb` constructor validates that `sections`, `preface`, `bibliography` are `Content::Section[]` — non-Section items raise `ContentError` at the construction site.
- `flavors/` (sibling of `lib/`) is excluded from the gemspec's `spec.files`.
- `spec/fixtures/flavors/sample/` is a synthetic, flavor-neutral fixture used by the gem's own tests.
- `flavors/PACKAGING.md` documents the flavor gem convention for external authors.

A flavor is rendered by pointing `Arroolio::ConfigDrivenPipeline` at the flavor directory:

```ruby
Arroolio::ConfigDrivenPipeline.render(xml, io: io, flavor_dir: '/path/to/flavor')
```

Or via CLI: `exe/arrolio2pdf input.xml output.pdf /path/to/flavor`.

The user's principle: **"OIML FLAVOR SHOULD ONLY BE CONFIGURATION — like how the XSL is PURE CONFIGURATION!! NO CODE!"** A flavor is XSL + 3 generated YAML files. Zero Ruby.

## Two-pass model — the central architectural invariant

```
Content tree + LayoutSpec
        ↓  (layout pass)
Engine::Paged
        ↓
Output::Page[]   ← medium-neutral contract between Engine and Renderer
        ↓  (render pass)
Renderer::Pdf
        ↓
PDF bytes (via Eikogram::Pdf)
```

**Output::Page[] is the only contract between Engine and Renderer.** The renderer must never make layout decisions — every coordinate, style, and content reference comes from the Output tree. Future renderers (PostScript, PPML, in-memory test canvas) walk the same tree.

Each layer is independently testable. Keep layer boundaries airtight: Content knows nothing about pages or PDF; Engine knows nothing about PDF bytes; Renderer knows nothing about layout algorithms.

## Ractor safety — the Context architecture (non-negotiable)

**A Context architecture is the solution for Ractor safety.**

- `Arrolio::Context` (`lib/arrolio/context.rb`) is the single owner of mutable state: logger settings, the font-metrics registry and the per-context `Artifacts` cache (parsed PARG grammar artifacts). Each Ractor owns its own Context (`Context.current`, stored in Ractor-local storage); `Context.use`/`isolated` scope one explicitly. `ConfigDrivenPipeline`, `GlyphMeasurer` and `ModelLanguage.parse_document` accept an explicit `context:`.
- `Arrolio::Global` (`lib/arrolio/global.rb`) is the explicit home of runtime-registered GLOBAL READ-ONLY content: entries are deep-frozen (`Ractor.make_shareable`) and the registry rebinds to a new frozen snapshot on registration, so every Ractor reads the same shareable data. Registration (`register`, `reset!`) is main-Ractor only and raises `RactorContractError` elsewhere; `Global.load(name) { value }` lazily registers on the main Ractor and returns the frozen snapshot afterwards (a worker that asks for a never-loaded entry gets `RactorContractError`). Static tables are declared as deep-frozen constants instead (`Diagnostics::REGISTRY`, `Psm::SCHEMA`, `LayoutSpec` constants, `AfmMetrics::UNICODE_GLYPH_NAMES`) — no load-time mutation of a global.
- **GLOBAL READ-ONLY content can be shared** across Ractors — `Global` entries, frozen constants (every `Arrolio` constant passes `Ractor.shareable?`; use `Ractor.make_shareable` for computed/nested tables), immutable value objects (`Native::Flavor`/`Metadata`/`Pipeline` are deep-frozen), the deep-frozen `LayoutSpec` with its `Style::Registry` (every style resolved at construction, nothing mutated afterwards), the frozen shareable `Flavor::Registry` snapshot, the deep-frozen **`Content::Document`** (`Content::Document.new` ends with `Ractor.make_shareable(self)` — parse XML once via `ConfigDrivenPipeline#parse` on the main Ractor, then hand the Document to `#render`/`#layout_psm` on any Ractor), and the scanned **system font index** (`FontScanner` publishes it via `Global.load(:font_scanner_index)`; workers read the snapshot and never rescan — concurrent Fontisan scanning is slow, see fontist/fontisan#484). Sharing is safe by construction, never by assumption; a non-main Ractor can only read constants holding shareable values. `ModelLanguage::Parser.artifact` publishes the sealed PARG artifact through `Global` on the main Ractor; a worker that parses before that builds a private copy on its own Context.
- **CONTEXT information is NOT shared** unless explicitly useful and proven safe — caches, logger config, artifact caches and per-render state stay on the Context that owns them. Never pass a Context across a Ractor boundary. Renderer state (`Renderer::Pdf` ivars) is owned per renderer instance.
- **No setup step**: `require 'arrolio'` calls `Arrolio::Context.warm!` on the requiring (main) Ractor, resolving the whole autoload tree and the native extension. Ractors can then use the public API directly (`Ractor.new { ... }`). `Context.warm!` remains available and idempotent.
- **Parallel fan-out** goes through `Arrolio::Parallel` (`lib/arrolio/parallel.rb`): `render`/`render_pdfs`/`layout_jsons` over `Arrolio::Native`, or `map` with any worker-safe API — including the whole pure-Ruby pipeline (`ConfigDrivenPipeline.render`). A block must respect Ruby's isolation rule (3.4: no outer captures, `ArgumentError`; 4.1+: shareable captures allowed, unshareable ones `Ractor::IsolationError`). One Ractor per job with `Ractor.select` and bounded `workers:` is the only messaging pattern that behaves the same across Rubies (`Ractor::Port` is 4.0+; loop-shaped workers intermittently deadlock on 3.3; `Ractor.select` deadlocks after a worker failure on 3.3, so 3.3 runs sequentially). Results are in input order; failures raise `Parallel::WorkerError` (`index`, `cause` = the worker's exception, rebuilt on the main Ractor). Without usable Ractors (JRuby, TruffleRuby, Windows, Ruby 3.3) or with `workers: 1` it degrades to sequential execution.
- **The dependency floors are what make the pure-Ruby pipeline worker-safe** (no Arrolio guard remains on it): rexml >= 3.4.5 dropped the class-variable entity limit, eikogram-pdf >= 0.8.15 moved the PDF model to a Context architecture (its `Fonts`/`Images` attach to the page-tree root's `/Resources`), fontisan >= 0.4.66 stopped memoizing `TrueTypeFont.@arg_processor` and avoided the per-object prototype clone (#482), and >= 0.4.67 makes Fontisan worker-safe on Ruby 4.1 (fontist/fontisan#485 — no more `class_eval` in `BinData::BasePrimitive#method_missing` in a worker, so the two Fontisan worker specs are ungated); the remaining `BinData::Struct` per-instance singleton-method clone is fontist/fontisan#484 — concurrent Fontisan parsing is still slow, which is why the font index is shared; mml >= 2.4.20 runs on lutaml 0.12's Context instead of the `GlobalContext` Singleton. The only contract errors left: registration APIs (`Global.register`/`reset!`, `Flavor::Registry.register`/`reset!`) are main-Ractor only, and `Font::Resolver`'s Fontist lookup needs the application's boot phase — `Fontist.publish_ractor_state!` in the main Ractor; a worker without it gets `Arrolio::RactorContractError` (never a silently empty lookup). Fontist is never `require`d by the gem; a consumer that wants step 3 of the resolution chain loads it (and the default suite never does — `spec/arrolio/font/resolver_fontist_integration_spec.rb` runs it opt-in with `ARROLIO_FONTIST_SPEC=1`). Worker-safe by construction: AFM metrics (glyph names come from the gem's own shareable table), YAML/Style/LayoutSpec loading, PSM/PPS/ModelLanguage parse+print (Parsanol's own Context architecture), and the stateless native engine (`Arrolio::Native`, extension marked `rb_ext_ractor_safe(true)`, availability in the frozen `NATIVE_STATE` constant). Output is deterministic: the XMP packet carries `CreateDate`/`ModifyDate` only when the metadata has `created_at`/`modified_at`, so identical inputs render identical bytes on any Ractor (worker output is byte-identical to the main Ractor's).
- **Specs**: `spec/arrolio/ractor_conformance_spec.rb` (public API inside `Ractor.new` with no setup step, no main→worker leaks, the pure-Ruby pipeline in a worker, registration contract errors) and `spec/arrolio/context_spec.rb`.

## Project state (as of 2026-09-01)

The generic config-driven pipeline renders the OIML r060/1 fixture to a 28-page A4 PDF matching the mn2pdf v2.55 reference at **68.92% text parity, 28/28 pages** (`bundle exec rake parity:check`). 452 specs, 0 rubocop offenses, 214 files.

What's in the gem (core, flavor-agnostic):
- `lib/arrolio/{content,style,layout_spec,font,font_metrics,glyph_measurer,inline_run,text_layout,flowable,flowables,frame,flow_context,engine,output,renderer,harness,flavor}/`
- `lib/arroolio/generic_adapter.rb` — dispatch + document glue; per-concern conversion lives in included seams under `lib/arroolio/generic_adapter/` (FootnoteExtraction, TableConversion, InlineRunCollection, HeadingExtraction, ListConversion, MetadataExtraction, DocumentExtraction). Adding an element family = a module + one include.
- `lib/arroolio/generic_flow_builder.rb` — `build()` + dispatch; per-family emission seams under `lib/arroolio/generic_flow_builder/` (Sequences, Terms, Notes, Figures, Lists, Bibliography, Tables).
- `lib/arroolio/config_driven_pipeline.rb` — orchestrates adapter + flow builder + engine + renderer + ToC; resolves fonts via fontist (`FontScanner`).
- `lib/arroolio/renderer/pdf.rb` — page emission; Eikogram::Pdf coupling points in `lib/arroolio/renderer/pdf/` (FontEmbedding, Assets, Metadata). The renderer never measures glyph widths — `Line::PlacedRun` carries `chunk_widths` from the breakers.
- `lib/arroolio/asset_resolver.rb`, `lib/arroolio/toc_builder.rb` — generic helpers (both with direct specs).
- `exe/arrolio2pdf` — generic CLI taking a flavor directory argument.
- `scripts/xsl_to_config.rb` — generates all three flavor YAML files from an XSL stylesheet.
- `data/arrolio/` — AFM metrics + glyphlist for the 14 PDF standard fonts (core data, not flavor data).

What's outside the gem (flavor artifacts):
- `flavors/oiml/{layout_spec,adapter_rules,flow_rules}.yml` — generated by `xsl_to_config.rb` from the authoritative XSL at `~/src/mn/metanorma-taste/data/oiml/oiml.xsl`.
- `spec/fixtures/flavors/sample/` — synthetic flavor-neutral fixture for the gem's tests.

What's open (intentionally — see `TODO.complete/`, frontmatter `status:` is authoritative):
- TODO 87: odd/even page templates beyond header parity (headers mirror; templates don't).
- TODO 88: hyphenation support.
- TODO 90: MathML mfrac true stacking (the open piece).
- TODO 93: figure text searchability (figures render as images; the reference's figure text extracts).
- TODO 96: pagination drift parity — the master ledger: remaining region deficits, keep-rules negative results (the reference does NOT enforce widows; term entries are NOT atomic), the heading-gap coupled-landing recipe, and the C2 margin-unification decode (a dedicated re-tuning session, not a release-day change).
- TODOs 53-62 are DONE (second flavor spike, manifest contract, header/footer config, adapter MECE, strict typing, packaging docs, XSL profiles, footnote fidelity, typed errors, fontist).

The TODO files in `TODO.complete/` and `TODO.implementation/` are the roadmap. `TODO.complete/README.md` covers the parity roadmap; `TODO.implementation/README.md` covers the foundation phase plan.

**Naming:** the code uses `Arroolio` (one r); the gemspec/gem name is also `arrolio`. Some TODO files use `Arroolio` (two r's) — the code is authoritative.

## Commands

```bash
bundle exec rake            # rspec + rubocop (the default task)
bundle exec rspec           # full suite
bundle exec rspec spec/arrolio/style_spec.rb                  # one file
bundle exec rspec spec/arrolio/style_spec.rb:42               # one example by line
bundle exec rspec -t ~e2e   # skip slow end-to-end specs
bundle exec rubocop
bundle exec rubocop -A      # auto-correct safe offences

# Render any flavor via the generic CLI:
bundle exec ruby exe/arrolio2pdf input.xml out.pdf flavors/oiml

# Regenerate a flavor's YAML from its XSL (development time, not runtime):
bundle exec rake flavor:generate XSL=path/to/flavor.xsl OUT=flavors/name
# Or directly:
bundle exec ruby scripts/xsl_to_config.rb path/to/flavor.xsl flavors/name
```

The OIML reference PDF for r060/1 is at `~/src/mn/mn-samples-oiml/_site/documents/r060/1/document.pdf` (mn2pdf v2.55, 28 pages). The OIML fixture XML is at `~/src/mn/mn-samples-oiml/_site/documents/r060/1/document.presentation.xml`.

`eikogram-pdf` comes from RubyGems (`~> 0.8, >= 0.8.15`); the source lives at `eikogram/eikogram-pdf-ruby` (`~/src/claricle/pdfrb` is the pre-rename checkout).

## Architectural conventions (non-negotiable)

- **`autoload` only — never `require_relative`, never `require` for internal code.** Autoloads live in the immediate parent namespace's file (create that file if it doesn't exist yet). Example: classes under `Arroolio::Content::*` are autoloaded from `lib/arrolio/content.rb`, which itself is autoloaded from `lib/arrolio.rb`.
- **Nested module/class style, NOT compact.** Always write `module Arroolio; class Foo; end; end`, never `class Arroolio::Foo`. Compact style breaks Ruby's lexical constant lookup — sibling constants resolved by short name (e.g. `FontMetrics::Registry` inside `class Arroolio::GlyphMeasurer`) won't autoload.
- **`# frozen_string_literal: true` at the top of every Ruby file.**
- **Immutable value objects.** Models that cross a layer boundary freeze in their constructor and define `==`, `eql?`, `hash` by value. Builders accumulate into Arrays; the immutable node is constructed in one shot.
- **Dispatch by `is_a?` and `role` Symbols, not by `respond_to?`.** Each content/layout node carries a `style_id` Symbol used for style registry lookup.
- **No `send` to private methods, no `instance_variable_set`/`instance_variable_get`, no `respond_to?` type checks.** Redesign the boundary instead of bypassing encapsulation.
- **No `double()` in specs.** Use real model instances, or `Struct.new(...)` stand-ins for plain data.
- **No hand-rolled `to_h`/`from_h`/`to_json`/`serialize` on model classes.** (Style::Definition#to_h is allowed: Definition is a value object whose Hash form is internal config shape, not a persisted wire contract.)
- **Validation in constructors.** Bad input raises typed errors from `Arroolio::Error` (`ContentError`, `LayoutSpecError`, `LayoutError`, `RenderError`) carrying structured metadata, not generic `RuntimeError`.
- **No flavor artifacts in the gem.** No OIML/ISO/IEC/BSI Ruby, YAML, or XSL under `lib/` or `data/`. Flavors live in `flavors/` (excluded from the gemspec).
- **No class-level/module-level mutable state.** Mutable state belongs on an `Arrolio::Context` (per-Ractor); module-level APIs are facades over `Context.current`. Global constants must be frozen/shareable.

## Design principles for new code

When extending any layer, apply OCP/DRY/MECE strictly:

- **Open/Closed:** adding a new flavor = adding a `flavors/<name>/` directory with XSL + 3 generated YAML files. Zero core changes. Adding a new flowable, content node, renderer, or visitor = *registering* a new class — not editing a switch statement.
- **MECE per layer:** Content describes *what*, LayoutSpec describes *how*, Engine produces *where*, Output freezes the result, Renderer emits bytes. Flavor describes *what the source format looks like* (adapter_rules.yml) and *how to lay it out* (flow_rules.yml + layout_spec.yml). If a class reaches across these boundaries, the responsibility is in the wrong place.
- **Greedy line breaking** is the only breaker today. When Knuth-Plass lands (TODO 12), it plugs into `TextLayout::*` without touching flowables or the engine.
- **Specs follow layer boundaries.** Each layer has its own spec directory; the `:e2e` tag is reserved for full-pipeline specs. The gem's own specs use the synthetic `spec/fixtures/flavors/sample/` flavor — they never depend on OIML.

## Renderer/Eikogram::Pdf coupling notes

- Fonts (`Document::Fonts#add`) and images (`Document::Images#add`) attach to the **page-tree root's** `/Resources` (`Document::Pages#attach_resource`), and pages inherit them (s7.7.3.2); the writer copies the root resources onto every page that lacks its own. The renderer therefore never sets a page-level `/Resources` — an empty page dict would shadow the inherited fonts (that was the pdfrb-era workaround, and it produced pages with no fonts under eikogram-pdf). Embedded fonts go through the same `attach_resource(:Font, key, ref)`.
- Margin contract (see `Flowable`'s doc): TextFlowable (and HeadingFlowable) count `space_before/after` inside height/emit; List/Image/Table-based flowables do not — spacing around them travels as explicit Spacers. The engine collapses via `Engine::MarginCollapse`; do NOT unify without a dedicated re-tuning session (decoded in TODO 96).
- Header/footer styling comes from `layout_spec.yml` (`header_footer:` block); font resolution goes through fontist (`FontScanner`) with AFM fallback for the 14 standard fonts.
- Parity workflow: `bundle exec rake parity:check` / `parity:diff PAGE=N`; drift-map tooling and diagnostic cautions live in TODO 96.
- XMP dates (`xmp:CreateDate`/`xmp:ModifyDate`) come only from `metadata[:created_at]`/`metadata[:modified_at]`; never stamp the render time (byte determinism).

## Key files to read first

- `lib/arrolio.rb` — the autoload tree; this is the map of every module.
- `lib/arrolio/error.rb` — the typed error hierarchy; raise these, never `RuntimeError`.
- `lib/arrolio/config_driven_pipeline.rb` — the end-to-end orchestration: adapter → flow builder → engine → ToC → renderer.
- `lib/arrolio/generic_adapter.rb` — XML → `Content::Document`, driven by `adapter_rules.yml`.
- `lib/arrolio/generic_flow_builder.rb` — `Content::Document` → flowables, driven by `flow_rules.yml`.
- `scripts/xsl_to_config.rb` — generates all three flavor YAML files from an XSL stylesheet.
- `spec/fixtures/flavors/sample/` — the synthetic flavor-neutral fixture used by the gem's specs.
- `flavors/oiml/` — the real OIML flavor (generated YAML + upstream XSL); lives outside the gem package.
- `TODO.complete/README.md` — parity roadmap and critical path.
- `TODO.implementation/README.md` — foundation phase plan.
