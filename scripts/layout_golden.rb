#!/usr/bin/env ruby
# frozen_string_literal: true

# Layout.json golden suite.
#
# Builds a small deterministic PSM document from a fixed LayoutSpec:
# a text page with heading, inline runs and a footnote, a second text
# page, and a manual page carrying rect/line/image boxes. The document
# is emitted through Engine::Paged + Psm::Emitter and validated against
# schemas/psm.schema.json; the first lowered PPS page is validated
# against schemas/pps.schema.json. Both are canonicalized and diffed
# against spec/fixtures/golden/layout.json and
# spec/fixtures/golden/page-1.pps.json with Harness::LayoutJsonDiff.
#
# Usage:
#   bundle exec ruby scripts/layout_golden.rb             # check the goldens
#   GENERATE=1 bundle exec ruby scripts/layout_golden.rb  # rewrite the goldens
#   bundle exec rake layout:golden
#
# Exit status: 0 on match, 1 on schema errors or golden mismatches.

$LOAD_PATH.unshift(File.expand_path('../lib', __dir__))
require 'json'
require 'fileutils'
require 'arrolio'
require_relative 'schema_validator'

module LayoutGolden
  ROOT = File.expand_path('..', __dir__)
  GOLDEN_DIR = File.join(ROOT, 'spec', 'fixtures', 'golden')
  GOLDEN_PATH = File.join(GOLDEN_DIR, 'layout.json')
  PPS_PATH = File.join(GOLDEN_DIR, 'page-1.pps.json')
  TITLE = 'Golden layout sample'
  MAX_REPORTED_DIFFERENCES = 10
  LAYOUT_SPEC_YAML = <<~YAML
    default_page_template: body
    page_templates:
      body:
        page_size: A4
        margins: { top: 50, bottom: 70, left: 50, right: 50 }
    styles:
      body: { font_name: Times-Roman, font_size: 11, line_spacing: 1.2 }
      heading_1: { parent: body, font_name: Times-Bold, font_size: 16 }
      strong: { parent: body, font_name: Times-Bold }
      em: { parent: body, font_name: Times-Italic }
      monospace: { parent: body, font_name: Courier }
      footnote: { parent: body, font_size: 9 }
  YAML

  module_function

  def layout_spec
    Arrolio::LayoutSpec::Loader.load(LAYOUT_SPEC_YAML)
  end

  def flowables(spec)
    body = spec.resolve_style(:body)
    heading = spec.resolve_style(:heading_1)
    footnote = golden_footnote
    [
      Arrolio::Flowables::HeadingFlowable.new(
        'Introduction', level: 1, number: '1', id: 'sec-1', style: heading
      ),
      text_flowable('Hello, golden world.', body),
      inline_runs_flowable(spec),
      Arrolio::Flowables::FootnoteMarkerFlowable.new(
        footnote, style: spec.resolve_style(:footnote)
      ),
      Arrolio::Flowables::PageBreak.new,
      Arrolio::Flowables::HeadingFlowable.new(
        'Details', level: 1, number: '2', id: 'sec-2', style: heading
      ),
      text_flowable('Another clause body.', body)
    ]
  end

  def text_flowable(text, style)
    Arrolio::Flowables::TextFlowable.new([Arrolio::InlineRun.new(text, style: style)], style: style)
  end

  def inline_runs_flowable(spec)
    body = spec.resolve_style(:body)
    runs = [
      Arrolio::InlineRun.new('Inline runs: ', style: body),
      Arrolio::InlineRun.new('bold', style: spec.resolve_style(:strong)),
      Arrolio::InlineRun.new(', ', style: body),
      Arrolio::InlineRun.new('italic', style: spec.resolve_style(:em)),
      Arrolio::InlineRun.new(' and ', style: body),
      Arrolio::InlineRun.new('monospace', style: spec.resolve_style(:monospace)),
      Arrolio::InlineRun.new('.', style: body)
    ]
    Arrolio::Flowables::TextFlowable.new(runs, style: body)
  end

  def golden_footnote
    paragraph = Arrolio::Content::Paragraph.new(
      [Arrolio::Content::InlineRun.new('A footnote body.', style_id: :body)],
      style_id: :footnote
    )
    Arrolio::Content::Footnote.new(marker: '1', body: [paragraph], id: 'fn-1')
  end

  # Third page: shapes cannot come from the text engine, so it is a
  # manual Output::Page carrying rect/line/image boxes.
  def manual_page(number, page_size)
    region = Arrolio::Output::Region.new(
      name: :body, x: 50, y: 50, width: 495, height: 700,
      placed_boxes: [
        Arrolio::Output::PlacedBox.rect(x: 60, y: 500, width: 100, height: 20,
                                        stroke_width: 1.0, stroke_color: 'black'),
        Arrolio::Output::PlacedBox.line(x1: 60, y1: 400, x2: 200, y2: 400,
                                        stroke_width: 0.5, stroke_color: 'black'),
        Arrolio::Output::PlacedBox.image(x: 60, y: 300, width: 100, height: 50,
                                         image_ref: 'assets/fig.png')
      ]
    )
    Arrolio::Output::Page.new(number: number, template_name: :body,
                              page_size: page_size, regions: { body: region })
  end

  def document
    spec = layout_spec
    engine = Arrolio::Engine::Paged.new(layout_spec: spec, flowables: flowables(spec))
    pages = engine.layout
    pages += [manual_page(pages.length + 1, spec.page_template.page_size)]
    Arrolio::Psm::Emitter.emit(pages, document: { title: TITLE }, layout_spec: spec)
  end

  def psm_hash(document = self.document)
    Arrolio::Psm::Serializer.to_h(document)
  end

  def pps_hash(document = self.document)
    presentation = Arrolio::Pps::Lowering.lower_document(document).first
    Arrolio::Pps::Serializer.to_h(presentation)
  end

  def canonical_json(hash)
    Arrolio::Harness::LayoutJsonDiff.canonical_json(hash)
  end

  def page_count(hash)
    Array(hash['pages']).length
  end

  def box_count(hash)
    Array(hash['pages']).sum do |page|
      Array(page['regions']).sum { |region| Array(region['items']).length }
    end
  end

  def generate(io: $stdout, err: $stderr)
    layout = document
    psm = psm_hash(layout)
    pps = pps_hash(layout)
    return 1 unless schemas_valid?(psm, pps, err)

    FileUtils.mkdir_p(GOLDEN_DIR)
    File.write(GOLDEN_PATH, canonical_json(psm))
    File.write(PPS_PATH, canonical_json(pps))
    io.puts "layout golden regenerated — #{page_count(psm)} pages, #{box_count(psm)} boxes"
    0
  end

  def check(io: $stdout, err: $stderr)
    layout = document
    psm = psm_hash(layout)
    pps = pps_hash(layout)
    return 1 unless schemas_valid?(psm, pps, err)

    problems = golden_problems('layout.json', GOLDEN_PATH, psm, err) +
               golden_problems('page-1.pps.json', PPS_PATH, pps, err)
    return 1 unless problems.empty?

    io.puts "layout golden OK — #{page_count(psm)} pages, #{box_count(psm)} boxes"
    0
  end

  def schemas_valid?(psm, pps, err)
    errors = SchemaValidator.errors('psm', psm) + SchemaValidator.errors('pps', pps)
    return true if errors.empty?

    err.puts "layout golden schema errors: #{errors.length}"
    errors.first(MAX_REPORTED_DIFFERENCES).each { |error| err.puts "  #{error}" }
    false
  end

  def golden_problems(label, path, actual, err)
    unless File.exist?(path)
      err.puts "#{label}: golden file missing (run with GENERATE=1 to create)"
      return [:missing]
    end

    expected_text = File.read(path)
    expected = JSON.parse(expected_text)
    result = Arrolio::Harness::LayoutJsonDiff.diff(expected, actual)
    return report_differences(label, result[:differences], err) unless result[:equal]

    canonical = canonical_json(actual)
    return [] if canonical == expected_text

    err.puts "#{label}: golden file is not canonical JSON (run with GENERATE=1 to rewrite)"
    [:noncanonical]
  end

  def report_differences(label, differences, err)
    err.puts "#{label}: #{differences.length} difference(s)"
    differences.first(MAX_REPORTED_DIFFERENCES).each { |difference| err.puts "  #{difference}" }
    if differences.length > MAX_REPORTED_DIFFERENCES
      err.puts "  ... and #{differences.length - MAX_REPORTED_DIFFERENCES} more"
    end
    [:mismatch]
  end

  def run(env: ENV, io: $stdout, err: $stderr)
    if env['GENERATE'] == '1'
      generate(io: io, err: err)
    else
      check(io: io, err: err)
    end
  end
end

exit(LayoutGolden.run) if File.expand_path($PROGRAM_NAME) == File.expand_path(__FILE__)
