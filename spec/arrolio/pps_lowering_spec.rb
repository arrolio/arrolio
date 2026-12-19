# frozen_string_literal: true

require 'spec_helper'
require_relative '../../scripts/schema_validator'

RSpec.describe Arrolio::Pps::Lowering do
  let(:layout) do
    Arrolio::LayoutSpec::Loader.load(<<~YAML)
      default_page_template: body
      page_templates:
        body: { page_size: A4, margins: { all: 50 } }
      styles:
        body: { font_name: Times-Roman, font_size: 11 }
    YAML
  end

  def text_flowable(text, style)
    runs = [Arrolio::InlineRun.new(text, style: style)]
    Arrolio::Flowables::TextFlowable.new(runs, style: style)
  end

  def psm_for(flowables)
    engine = Arrolio::Engine::Paged.new(layout_spec: layout, flowables: flowables)
    engine.layout
    engine.to_psm
  end

  def manual_psm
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
    page = Arrolio::Output::Page.new(number: 1, template_name: :body,
                                     page_size: [595.28, 841.89], regions: { body: region })
    Arrolio::Psm::Emitter.emit([page])
  end

  describe '.lower_document' do
    it 'lowers a PSM document to schema-valid PPS pages' do
      psm = psm_for([text_flowable('Hello, world.', layout.resolve_style(:body))])
      presentations = described_class.lower_document(psm)
      hash = Arrolio::Pps::Serializer.to_h(presentations.first)

      expect(presentations.length).to eq(psm.pages.length)
      expect(SchemaValidator.errors('pps', hash)).to eq([])
      expect(hash['schema']).to eq('arrolio.pps')
      expect(hash['schema_version']).to eq('0.1.0')
      expect(hash['page']['number']).to eq(1)
    end

    it 'lowers text blocks to marked content and glyph text ops' do
      psm = psm_for([text_flowable('Hello', layout.resolve_style(:body))])
      presentation = described_class.lower_document(psm).first
      ops = presentation.ops

      expect(ops.first).to be_a(Arrolio::Pps::BeginMarkedContentOp)
      expect(ops.first.tag).to eq('P')
      expect(ops.first.mcid).to eq(0)
      expect(ops.first.struct_id).to eq("struct-#{psm.pages.first.regions.first.items.first.id}")
      expect(ops[1]).to be_a(Arrolio::Pps::GlyphTextOp)
      expect(ops[1].run.text).to eq('Hello')
      expect(ops[1].run.advances.length).to eq(5)
      expect(ops.last).to be_a(Arrolio::Pps::EndMarkedContentOp)
    end

    it 'assigns font resource ids referenced by glyph runs' do
      psm = psm_for([text_flowable('Font', layout.resolve_style(:body))])
      presentation = described_class.lower_document(psm).first
      run = presentation.ops.find { |op| op.is_a?(Arrolio::Pps::GlyphTextOp) }.run

      expect(presentation.resources.fonts.keys).to eq(['F1'])
      expect(presentation.resources.fonts['F1'].name).to eq('Times-Roman')
      expect(run.font).to eq('F1')
    end

    it 'lowers image and path boxes to draw ops' do
      psm = manual_psm
      presentation = described_class.lower_document(psm).first
      draw_bodies = presentation.ops.grep(Arrolio::Pps::DrawOp).map(&:body)

      expect(draw_bodies.map(&:class)).to eq([Arrolio::Pps::PathDraw,
                                              Arrolio::Pps::PathDraw,
                                              Arrolio::Pps::ImageDraw])
      expect(draw_bodies.last.image).to eq('I1')
      expect(presentation.resources.images['I1'].format).to eq('png')
      expect(presentation.resources.images['I1'].image_ref).to eq('assets/fig.png')
    end

    it 'wraps images in Figure marked content' do
      presentation = described_class.lower_document(manual_psm).first
      tags = presentation.ops.grep(Arrolio::Pps::BeginMarkedContentOp).map(&:tag)

      expect(tags).to eq(['Figure'])
    end

    it 'is deterministic across lowerings' do
      psm = psm_for([text_flowable('Determinism', layout.resolve_style(:body))])
      first = Arrolio::Pps::Serializer.to_json(described_class.lower_document(psm).first)
      second = Arrolio::Pps::Serializer.to_json(described_class.lower_document(psm).first)

      expect(first).to eq(second)
      expect(first).to include('"schema": "arrolio.pps"')
    end
  end
end
