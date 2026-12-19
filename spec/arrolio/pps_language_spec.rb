# frozen_string_literal: true

require 'spec_helper'
require 'json'

RSpec.describe Arrolio::Pps::Language do
  let(:fixture_path) { File.expand_path('../../schemas/fixtures/pps/valid-minimal.json', __dir__) }
  let(:presentation) { described_class.from_h(JSON.parse(File.read(fixture_path))) }
  let(:text) { described_class.print(presentation) }

  def parse_error(source)
    described_class.parse(source)
    nil
  rescue Arrolio::LanguageError => e
    e
  end

  def shapes_presentation
    rect = Arrolio::Psm::Rect.new(x: 1.0, y: 2.0, width: 3.0, height: 4.0)
    path = [
      Arrolio::Psm::PathCommand.new(op: 'M', points: [[0.0, 0.0]]),
      Arrolio::Psm::PathCommand.new(op: 'Z', points: nil)
    ]
    run = Arrolio::Pps::GlyphRun.new(
      font: 'F1', text: 'x', advances: [5.0], direction: 'rtl', orientation: 'rotated',
      baseline: Arrolio::Psm::Point.new(x: 1.0, y: 2.0)
    )
    Arrolio::Pps::PagePresentation.new(
      page: Arrolio::Pps::PageRef.new(number: 2, page_master: nil),
      ops: [
        Arrolio::Pps::DrawOp.new(body: Arrolio::Pps::ShapeDraw.new(
          shape: 'ellipse', rect: rect, style: nil
        )),
        Arrolio::Pps::DrawOp.new(body: Arrolio::Pps::PathDraw.new(
          path: path, style: { 'color' => '#ff0000' }
        )),
        Arrolio::Pps::DrawOp.new(body: Arrolio::Pps::ImageDraw.new(image: 'I1', rect: rect)),
        Arrolio::Pps::GlyphTextOp.new(run: run),
        Arrolio::Pps::BeginAnnotationOp.new(
          kind: 'field', annotation_id: 'field-1', rect: rect, struct_parent: 3,
          target: { 'name' => 'amount' }
        ),
        Arrolio::Pps::EndAnnotationOp.new(annotation_id: nil)
      ],
      resources: Arrolio::Pps::Resources.new(fonts: nil, images: nil, colours: nil)
    )
  end

  describe '.parse and .print' do
    it 'round-trips the minimal fixture through canonical text' do
      parsed = described_class.parse(text)

      expect(parsed).to eq(presentation)
      expect(described_class.print(parsed)).to eq(text)
      expect(Arrolio::Pps::Serializer.to_h(parsed)).to eq(Arrolio::Pps::Serializer.to_h(presentation))
    end

    it 'prints canonical PPS op forms and sorts resource keys' do
      expect(text).to start_with("pps \"0.1.0\" {\n")
      expect(text).to include('draw_shape {')
      expect(text).to include('begin_marked_content {')
      expect(text).to include('glyph_text {')
      expect(text).to match(/^\s+end_marked_content,?$/)
      expect(text).to include('end_annotation {')
      expect(text).to include('format: png')
      expect(text).to include('style: {color: "#000000"}')
    end

    it 'accepts # and // line comments' do
      annotated = "# leading comment\n// another comment\n#{text}"
      expect(described_class.parse(annotated)).to eq(presentation)
    end

    it 'round-trips every draw, glyph text and annotation op shape' do
      model = shapes_presentation
      printed = described_class.print(model)

      expect(printed).to include('draw_shape {')
      expect(printed).to include('shape: ellipse')
      expect(printed).to include('draw_path {')
      expect(printed).to include('draw_image {')
      expect(printed).to match(/^\s+end_annotation,?$/)
      expect(described_class.parse(printed)).to eq(model)
      expect(described_class.print(described_class.parse(printed))).to eq(printed)
    end
  end

  describe 'error handling' do
    it 'rejects the wrong dialect' do
      error = parse_error("psm \"0.1.0\" {\n}\n")

      expect(error).to be_a(Arrolio::LayoutError)
      expect(error.message).to include('expected `pps` dialect')
    end

    it 'reports malformed syntax with line and column' do
      error = parse_error("pps \"0.1.0\" {\n  page: {\n")

      expect(error).to be_a(Arrolio::LayoutError)
      expect(error.message).to match(/line 2, column \d+: unterminated block/)
      expect(error.line).to eq(2)
      expect(error.column).to be >= 1
    end

    it 'rejects unknown root fields and unknown op forms' do
      unknown_field = parse_error(text.sub("pps \"0.1.0\" {\n", "pps \"0.1.0\" {\n  bogus: 1\n"))
      expect(unknown_field.message).to include('unknown field `bogus`')

      unknown_form = parse_error(text.sub('draw_shape {', 'mystery {'))
      expect(unknown_form.message).to include('unknown PPS form `mystery`')
    end

    it 'rejects unknown bare op words and non-form ops' do
      bare = parse_error(<<~PPS)
        pps "0.1.0" {
          page: {number: 1}
          ops: [mystery]
          resources: {}
        }
      PPS
      expect(bare.message).to include('unknown PPS op `mystery`')

      literal = parse_error(<<~PPS)
        pps "0.1.0" {
          page: {number: 1}
          ops: ["draw_shape"]
          resources: {}
        }
      PPS
      expect(literal.message).to include('ops must contain op forms')
    end

    it 'rejects unknown fields inside op forms and unknown constructors' do
      bad_shape = text.sub("      shape: rect\n", "      bogus: 1\n      shape: rect\n")
      expect(parse_error(bad_shape).message).to include('unknown field `bogus`')

      unknown_ctor = parse_error(text.sub('rect(72.0, 72.0, 451.28, 0.5)', 'blob(1, 2)'))
      expect(unknown_ctor.message).to include('unknown constructor `blob`')
    end

    it 'rejects missing required root fields and schema versions' do
      missing = parse_error("pps \"0.1.0\" {\n  page: {number: 1}\n}\n")
      expect(missing.message).to include('missing required field `ops`')

      versioned = parse_error(text.sub('pps "0.1.0"', 'pps "9.9.9"'))
      expect(versioned.message).to include('unsupported PPS schema version `9.9.9`')
    end

    it 'rejects malformed glyph runs and non-list ops' do
      not_list = parse_error(<<~PPS)
        pps "0.1.0" {
          page: {number: 1}
          ops: {}
          resources: {}
        }
      PPS
      expect(not_list.message).to include('`ops` must be a list of op forms')

      bad_run = parse_error(text.sub('advances: [7.3, 6.1]', 'advances: "wide"'))
      expect(bad_run.message).to include('advances')
    end
  end
end
