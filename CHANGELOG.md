# Changelog

All notable changes to the arrolio gem will be documented in this file.

## [Unreleased]

### Changed — 2026-12-26 (rake-compiler-dock 1.13.0 dock images; fontisan 0.4.67)

* The Ruby 4.1 native payloads are cross-built on the rake-compiler-dock
  1.13.0 stable base (released 2026-12-26): the `rb-sys-dock-image` action
  builds oxidize-rb/rb-sys's docker/ Dockerfiles at a pinned commit on the
  official `ghcr.io/rake-compiler/rake-compiler-dock-image:1.13.0-mri-<platform>`
  bases and exports RCD_IMAGE; the `ghcr.io/arrolio/ruby-dock` overlay
  (`dock-image.yml`, `.github/dock`) is dropped. The 1.13.0 images carry
  the Ruby 4.1.0 final cross-rubies (ABI 8) and the upstream osxcross
  shebang fix (rake-compiler-dock#223).
* `fontisan >= 0.4.67`: Fontisan is worker-safe on Ruby 4.1
  (fontist/fontisan#485 — no more `class_eval` in
  `BinData::BasePrimitive#method_missing` in a worker); the two
  Fontisan-in-a-worker specs are ungated on Ruby 4.1.
* The lutaml pin stays (`>= 0.12.44, < 0.12.48`): 0.12.49 restored the Ruby
  4.1 platform gems for Linux/macOS only — its `x64/aarch64-mingw-ucrt`
  gems are still capped `< 4.1.dev` until magnus carries the 64-bit
  `rb_len_t` — while 0.12.47 is `< 4.2.dev` on every platform.

### Changed — 2026-12-26 (nokogiri removed; Ruby 4.1.0 final payload)

* `scripts/xsl_to_config.rb` parses the XSL stylesheet through
  `Moxml.parse(..., adapter: :leptris)` instead of Nokogiri; the generated
  `layout_spec.yml` / `adapter_rules.yml` / `flow_rules.yml` are
  byte-identical to the Nokogiri output on the OIML stylesheet.
  `nokogiri` is dropped as a dependency; `moxml >= 0.6.72` and
  `leptris >= 1.10.12.0` are direct dependencies. (nokogiri 1.19.8 caps at
  Ruby `< 4.1.dev`, so this was the last arrolio-owned 4.1 install
  blocker.)
* The Ruby 4.1 payload is now cross-built from the released Ruby 4.1.0
  (`ghcr.io/arrolio/ruby-dock:<platform>-4.1.0`), no longer from
  4.1.0-preview2: `ruby/setup-ruby` v1.350.0 installs 4.1.0 final in CI,
  so the 4.1 smoke jobs and the rake matrix run the real 4.1.0. The dock
  overlay stays until rake-compiler-dock ships a stable 1.13.0 with
  Ruby 4.1.0 (rake-compiler-dock#222, PR #226); the workflow comments
  carry that tracker.
* `lutaml >= 0.12.44, < 0.12.48` is pinned: lutaml 0.12.48 (2026-12-26)
  regressed its platform gems to Ruby `< 4.1.dev` (0.12.47 allows
  `< 4.2.dev`), which pushes Ruby 4.1 installs onto a source build that
  fails (lutaml/lutaml#1957). The constraint goes away once lutaml ships
  4.1-capable platform gems again.

### Changed — 2026-12-25 (deterministic output, shareable Content::Document, Ruby 4.1.0, fontisan 0.4.66)

* The XMP packet carries `xmp:CreateDate`/`xmp:ModifyDate` only when the
  metadata provides `created_at`/`modified_at`. The renderer used to stamp
  the current time on every render, so two renders of the same document
  differed byte-wise; the pure-Ruby pipeline is now deterministic and a
  worker Ractor's PDF is byte-identical to the main Ractor's.
* `Content::Document` is deep-frozen and Ractor-shareable by construction
  (`Ractor.make_shareable(self)` in the constructor). `ConfigDrivenPipeline#parse`
  returns that Document; `#render`/`#layout_psm` accept it in place of XML,
  so the main Ractor parses once and every worker lays out the same shared
  document.
* Floors: `fontisan >= 0.4.66` (0.4.65 removed the per-object prototype
  clone — single-threaded font scanning 11 s → 4 s, 50 concurrent font
  loads 3.5 s → 0.7 s). Concurrent Fontisan parsing still collapses on
  `BinData::Struct`'s per-instance singleton methods (fontist/fontisan#484);
  the shared system font index neutralises it for the scan path.
* **Ruby 4.1.0 final**: the suite passes on 4.1.0 final (the pure-Ruby
  pipeline in workers, `Arrolio::Parallel` and the Fontist resolver
  included); the two Fontisan-in-a-worker examples are gated on 4.1 pending
  fontist/fontisan#485 (Ruby 4.1 forbids the lazy `class_eval` BinData
  performs on a main-Ractor class). Dock images for the released Ruby 4.1.0
  are built (`ghcr.io/arrolio/ruby-dock:<platform>-4.1.0`; the cross-build
  patches apply unchanged plus a musl `file.c` stdint patch), but the 4.1
  payload keeps the 4.1.0-preview2 cross-ruby until `ruby/setup-ruby` can
  install 4.1.0 in CI: a final-built binary does not load on preview2, while
  the preview2-built payload loads and passes the installed-gem smoke on
  4.1.0 final.

### Changed — 2026-12-25 (Ractor-safe dependency floors; eikogram-pdf)

* All floors raised to the versions that made the pure-Ruby pipeline
  worker-safe: `required_ruby_version >= 3.4.0`; `pdfrb` is replaced by its
  successor `eikogram-pdf` (`Eikogram::Pdf`, `~> 0.8, >= 0.8.15`, Context
  architecture); `fontisan >= 0.4.64`, `fontist ~> 3.0`, `mml >= 2.4.20`
  (lutaml 0.12 / moxml 0.6 underneath), `parsanol >= 1.8.21.2`,
  `nokogiri ~> 1.19`, `rb_sys ~> 0.9.130`, `rexml >= 3.4.5`.
* The renderer's main-Ractor guards are gone: `ConfigDrivenPipeline.render`
  (REXML adapter, Eikogram renderer, Fontisan metrics and embedding, Mml
  MathML) now runs inside a worker Ractor and produces byte-identical
  output to the main Ractor, so `Arrolio::Parallel.map` can fan the
  pure-Ruby pipeline out too. Only the registration APIs
  (`Global.register`/`reset!`, `Flavor::Registry.register`/`reset!`) stay
  main-Ractor only.
* `Font::Resolver`'s Fontist step now calls the real Fontist 3 API
  (`Fontist::SystemFont.find`, a read-only lookup of installed fonts — the
  previous code called a `Fontist.manifest` API that never existed and was
  silently swallowed). A worker resolves fonts once the application ran
  `Fontist.publish_ractor_state!` in the main Ractor; without it the lookup
  raises `Arrolio::RactorContractError` instead of resolving nothing.
  Font installation is the application's boot phase, never a render-time
  side effect.
* `Renderer::Pdf` no longer writes page-level `/Resources`: eikogram-pdf
  attaches fonts and images to the page-tree root and pages inherit them;
  the pdfrb-era page-level dict shadowed the inherited fonts (text was
  unextractable). Embedded fonts attach through the same
  `Document::Pages#attach_resource`.
* Cross-gem payloads cover Ruby 3.4/4.0/4.1 only (`RUBY_CC_VERSION
  4.1.0:4.0.7:3.4.11`); the `stable-ruby-versions` matrix is
  `[3.4, 4.0, 4.1]`.

### Added — 2026-12-25 (parallel fan-out over Ractors)

* `Arrolio::Parallel` (`lib/arrolio/parallel.rb`): `render`, `render_pdfs`
  and `layout_jsons` run one `Arrolio::Native` engine method over many
  documents, and `map` runs a self-contained block over any items, on up to
  `workers:` Ractors (default: one per processor). Each job owns a fresh
  `Arrolio::Context` while read-only content is shared; results come back in
  input order; a failing job raises `Arrolio::Parallel::WorkerError` with the
  job `index` and the worker's exception as `cause`. Without Ractors
  (JRuby, TruffleRuby, Windows) or with `workers: 1` the jobs run
  sequentially.

### Changed — 2026-12-19 (PSM/PPS model languages parse through PARG)

* `Arrolio::ModelLanguage::Parser` now parses through the sealed PARG
  grammar artifact (`data/arrolio/arrolio-model.json`, compiled from
  `data/arrolio/arrolio-model.parg`) with the `parsanol` gem; the
  hand-written lexer and recursive-descent parser are removed. Parse
  failures raise `Arrolio::LanguageError` with line and column from the
  PARG diagnostic. The `parsanol` runtime dependency is added.

### Added — 2026-12-19 (M3 — layout.json golden suite)

* `scripts/layout_golden.rb` and `rake layout:golden`: build a small
  deterministic PSM golden from a fixed LayoutSpec (heading, inline
  runs, footnote, second text page, manual rect/line/image page),
  validate it and its first lowered PPS page against the schemas, and
  diff them against `spec/fixtures/golden/layout.json` and
  `page-1.pps.json` with `Harness::LayoutJsonDiff` (`GENERATE=1`
  rewrites the goldens).
* `spec/arrolio/harness/layout_golden_spec.rb` covers schema validity,
  zero-difference re-emission, and exact canonical golden bytes.

### Added — 2026-12-19 (M3 — PSM and PPS model languages)

* `Arrolio::Psm::Language` and `Arrolio::Pps::Language` textual model
  languages: `parse` returns the typed model, `print` emits canonical,
  deterministic source (shared grammar in `Arrolio::ModelLanguage`).
  Supports comments, JSON string escapes, constructor calls (`rect`,
  `point`, `size`, `grid`, `range`, path commands) and typed forms;
  unknown fields, forms, constructors and malformed syntax raise
  `Arrolio::LanguageError`.
* Round-trip specs for the minimal JSON fixtures, canonical printing,
  comments, error cases, and the full OIML r060/1 PSM emitted by
  `ConfigDrivenPipeline.layout_psm`.

### Added — 2026-12-19 (M3 groundwork — Content annotations and CHAM entries)

* `Arrolio::Content::Annotation` value object (id, target, open-registry
  kind, params, headword, payload, value, layer, order, display_order,
  contributor) and `Content::Document#annotations` /
  `#annotation_layers`, with ContentError validation.
* `Arrolio::Frontend::Cham.parse_annotations` parses CHAM annotation
  entries (`target kind key=value... [headword][value]`) into
  `Content::Annotation` values; malformed lines emit `ARO-CONTENT-001`
  diagnostics instead of being dropped.
* `Arrolio::Frontend::Cham.parse_inline_markers` strips CHAM `{N}`/`{/N}`
  markers and returns half-open character-offset ranges on the clean
  text (overlapping and enclosed ranges supported); duplicate ids emit
  `ARO-CONTENT-002`, unmatched/unclosed markers emit `ARO-CONTENT-001`.

### Added — 2026-12-19 (M2 — CSS Paged Media front end, first slice)

* `Arrolio::Frontend::Css` compiler: `@page` rules (size, margins,
  named page selectors) compile into a `LayoutSpec`; style rules
  (`font-family`, `font-size`, `color`, `text-align`, margins,
  `line-height`, `break-before/after`, `text-decoration`) compile into
  layout styles.
* Loss ledger: unsupported properties → `ARO-CSS-001`, at-rules →
  `ARO-CSS-002`, selectors → `ARO-CSS-003`.

### Added — 2026-12-19 (M2 — XSL-FO 1.1 front end, first slice)

* `Arrolio::Frontend::Fo` compiler: `fo:simple-page-master` (page size,
  margins, region extents/body margins) compiles into a `LayoutSpec`;
  `fo:block`/`fo:inline` (font, size, align, colour, spacing, indents,
  line-height, keep/break) compile into styled flowables that feed
  `Engine::Paged` and emit a schema-valid PSM.
* Loss ledger: unsupported elements → `ARO-FO-001`, unsupported
  properties → `ARO-FO-002`, `fox:*`/`axf:*` vendor extensions →
  `ARO-FO-003`, each with the element path in `source`.

### Added — 2026-12-19 (M1 — typed PSM)

* `Arrolio::Psm` typed layout model (LayoutDocument → pages → regions →
  boxes → lines → text runs, streams/fragments, structure tree, anchors,
  placed annotations), `Arrolio::Psm::Serializer` (canonical `layout.json`)
  and `Arrolio::Psm::Emitter`.
* `Engine::Paged#to_psm` and `ConfigDrivenPipeline.layout_psm` emit the PSM;
  engine geometry is converted to canonical top-left points.
* `rake layout:emit` writes and schema-validates the OIML r060/1
  `layout.json` (28 pages, 1013 boxes, 310 content anchors).
* Text flowables carry their content node ids into the PSM anchors
  (headings and paragraphs); `LayoutSpec` page templates accept
  `character_grid`, emitted on the PSM page.
* Diagnostic code `ARO-PSM-003` (unsupported placed box kind).
* `Arrolio::Pps` typed rendering model and `Arrolio::Pps::Lowering` — pure
  PSM → PPS lowering (marked content, glyph text runs, draw ops, font and
  image resources), `Arrolio::Pps::Serializer` emitting schema-valid
  `arrolio.pps` JSON. `rake layout:emit` validates the lowered OIML
  r060/1 pages (28 pages, 3460 ops).
* PSM structure tree now carries one `StructNode` per text block (`P`),
  footnote text block (`Note`) and image (`Figure`) with a box ref, instead
  of a flat box-ref list.
* Footnote layout is shared between the PDF renderer and the PSM emitter
  (`Flowables::FootnoteMarkerFlowable.laid_out`); the PSM carries a
  `footnote` page region, a `stream-footnote` stream, `PlacedAnnotation`
  entries per footnote and `Anchor` entries (`kind: annotation`).
* `LayoutSpec` loads `annotation_lanes` as typed `LaneSpec` values (lane,
  size_ratio, gap, orientation, collision, allow_break) and `layers` as
  typed `Layer` values; `LayoutSpec#lane_for(kind)` resolves the lane for
  an annotation kind.

### Added — 2026-12-19 (M0 — model schemas)

* JSON Schemas (Draft 2020-12) for Content, LayoutSpec, PSM, PPS and
  diagnostics (`schemas/*.schema.json`), with valid/invalid fixtures.
* Shared diagnostic code registry (`schemas/diagnostic-codes.json`) and
  `Arrolio::Diagnostics` loader.
* Open annotation kind registry (`schemas/annotation-kinds.json`).
* Golden `layout.json` diff harness (`Arrolio::Harness::LayoutJsonDiff`,
  `scripts/layout_json_diff.rb`, `rake layout:diff`).
* Development dependency: `json_schemer` (schema validation only; no
  runtime dependency added to the gemspec).

### Added — 2026-12-20 (precompiled native gems: arrolio_native, cross-gem, release)

* `ext/arrolio_native`: magnus/rb-sys extension crate wrapping the
  `arrolio-rs` engine (`Arrolio::Native` module functions); `extconf.rb`
  emits a no-op Makefile on non-CRuby engines or with `ARROLIO_PURE_RUBY=1`
  so the ruby-platform gem always installs.
* `lib/arrolio/native.rb`: lazy `Arrolio::Native` loader and typed Ruby
  API — `Arrolio::Native::Flavor` (`.new`, `.load(directory)`),
  `Arrolio::Native::Metadata`, explicit keyword arguments on every entry
  point (`layout_json`, `pps_json`, `diagnostics_json`, `content_json`,
  `render_pdf`, `render_svg_pages`, `render_html`, `render_epub`,
  `validate_json`, `detect_dialect`, `format_model_language`) with no
  options hashes or hash-key lookups; a flavor directory (String or
  Pathname) is accepted in place of a Flavor object. The pure-Ruby backend
  remains the reference oracle.
* `Arrolio::Native::Pipeline` binds a flavor and keyword options once for
  reuse across documents, alongside `spec/arrolio/native_spec.rb`.
* `arrolio.gemspec`: `extensions` + `rb_sys` dependency; `rakelib/compile.rake`
  (`RbSys::ExtensionTask`), `gem:native:any` / `gem:platform:any` tasks.
* `.github/workflows/gem-build.yml` and `release.yml` (adapted from
  parsanol-ruby): `oxidize-rb/cross-gem` matrix for Ruby 3.2–4.0 across
  linux x86_64/aarch64 (glibc+musl), darwin arm64/x86_64 and mingw ucrt
  x64/arm64 with a `pre-script` that builds static libleptris
  (`.github/scripts/build-libleptris-static.sh`), the lib-only
  `x64-mingw32` stub, per-platform installed-gem smoke tests, and the
  trusted-publishing release job.
* `build_mingw32_stub.rb`, `.github/scripts/test_installed_gem.rb` and
  fixtures.

### Added — 2026-08-01 (initial scaffold)

* Project skeleton: gemspec, Gemfile, Rakefile, README.adoc, LICENSE,
  `.rspec`, `.gitignore`.
* `Arrolio::VERSION` (`0.1.0.alpha1`).
* `Arrolio::Error` base + typed subclasses (`LayoutError`,
  `RenderError`, `ContentError`, `LayoutSpecError`).
* Top-level autoload tree declaring the module structure: `Content`,
  `LayoutSpec`, `Engine`, `Output`, `Renderer`, `Style`,
  `FontMetrics`, `TextLayout`, `Flowables`, `Table`, `List`, `SVG`,
  `FieldRun`, `Composer`. Subclass implementations land in follow-up
  commits as code is ported from `Pdfrb::Layout::*`.
