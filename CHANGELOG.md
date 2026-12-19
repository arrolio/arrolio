# Changelog

All notable changes to the arrolio gem will be documented in this file.

## [Unreleased]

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
