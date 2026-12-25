# Changelog

All notable changes to the arrolio gem will be documented in this file.

## [Unreleased]

### Added — 2026-12-25 (parallel fan-out over Ractors)

* `Arrolio::Parallel` (`lib/arrolio/parallel.rb`): `render`, `render_pdfs`
  and `layout_jsons` run one `Arrolio::Native` engine method over many
  documents, and `map` runs a self-contained block over any items, on up to
  `workers:` Ractors (default: one per processor). Each job owns a fresh
  `Arrolio::Context` while read-only content is shared; results come back in
  input order; a failing job raises `Arrolio::Parallel::WorkerError` with the
  job `index` and the worker's exception as `cause`. Without Ractors
  (JRuby, TruffleRuby, Windows) or with `workers: 1` the jobs run
  sequentially. The pure-Ruby pipeline's REXML/Pdfrb/Fontisan/Mml/Fontist
  steps stay main-Ractor-only (`RactorContractError`), as before.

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
