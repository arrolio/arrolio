# frozen_string_literal: true

require 'spec_helper'
require_relative '../../scripts/schema_validator'

RSpec.describe Arrolio::Psm::Emitter do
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

  def engine_for(flowables)
    engine = Arrolio::Engine::Paged.new(layout_spec: layout, flowables: flowables)
    engine.layout
    engine
  end

  def emit_for(flowables, document: {})
    engine_for(flowables).to_psm(document: document)
  end

  def manual_page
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
    Arrolio::Output::Page.new(number: 1, template_name: :body, page_size: [595.28, 841.89],
                              regions: { body: region })
  end

  def footnote_page(footnote)
    region = Arrolio::Output::Region.new(
      name: :body, x: 50, y: 50, width: 495, height: 700, placed_boxes: []
    )
    Arrolio::Output::Page.new(number: 1, template_name: :body,
                              page_size: [595.28, 841.89],
                              regions: { body: region }, footnotes: [footnote])
  end

  def sample_footnote(id: 'fn-1', marker: '1')
    paragraph = Arrolio::Content::Paragraph.new(
      [Arrolio::Content::InlineRun.new('A footnote body.', style_id: :body)], id: id
    )
    Arrolio::Content::Footnote.new(marker: marker, body: [paragraph], id: id)
  end

  describe '.emit' do
    it 'emits a schema-valid PSM document for a single paragraph' do
      style = layout.resolve_style(:body)
      document = emit_for([text_flowable('Hello, world.', style)], document: { title: 'Test' })
      hash = Arrolio::Psm::Serializer.to_h(document)

      expect(SchemaValidator.errors('psm', hash)).to eq([])
      expect(document.pages.first.regions.first.items.first).to be_a(Arrolio::Psm::TextBlock)
      expect(hash['schema']).to eq('arrolio.psm')
      expect(hash['schema_version']).to eq('0.1.0')
    end

    it 'converts geometry to canonical top-left points' do
      style = layout.resolve_style(:body)
      document = emit_for([text_flowable('Hello', style)])
      page = document.pages.first
      body = page.regions.first
      block = body.items.first
      line = block.lines.first
      ascender = Arrolio::GlyphMeasurer.new(font_name: 'Times-Roman').ascender(font_size: 11.0)

      expect(page.media_box.width).to be_within(0.01).of(595.28)
      expect(page.media_box.height).to be_within(0.01).of(841.89)
      expect(body.rect.y).to be_within(0.01).of(50.0)
      expect(block.rect.y).to be_within(0.01).of(50.0)
      expect(line.baseline.y).to be_within(0.01).of(50.0 + ascender)
      expect(line.baseline.x).to be_within(0.01).of(50.0)
      expect(ascender).to be > 0
    end

    it 'emits glyph-level runs with per-character advances' do
      style = layout.resolve_style(:body)
      block = emit_for([text_flowable('Hello', style)]).pages.first.regions.first.items.first
      run = block.lines.first.items.first

      expect(run.font).to eq('Times-Roman')
      expect(run.font_size).to eq(11.0)
      expect(run.text).to eq('Hello')
      expect(run.direction).to eq('ltr')
      expect(run.orientation).to eq('upright')
      expect(run.advances.length).to eq(5)
      expect(run.advances).to all(be > 0)
    end

    it 'maps rect/line/image boxes to typed PSM Path and Image boxes' do
      document = described_class.emit([manual_page])
      hash = Arrolio::Psm::Serializer.to_h(document)
      items = document.pages.first.regions.first.items

      expect(SchemaValidator.errors('psm', hash)).to eq([])
      expect(items[0]).to be_a(Arrolio::Psm::Path)
      expect(items[0].path.map(&:op)).to eq(['M', 'L', 'L', 'L', 'Z'])
      expect(items[0].rect.y).to be_within(0.01).of(841.89 - 520.0)
      expect(items[1]).to be_a(Arrolio::Psm::Path)
      expect(items[1].path.map(&:op)).to eq(['M', 'L'])
      expect(items[2]).to be_a(Arrolio::Psm::Image)
      expect(items[2].image.resource).to eq('assets/fig.png')
    end

    it 'emits body stream fragments with page breaks' do
      style = layout.resolve_style(:body)
      long = text_flowable('word ' * 4000, style)
      document = emit_for([long])
      stream = document.streams.first

      expect(document.pages.length).to be > 1
      expect(stream.flow).to eq('body')
      expect(stream.fragments.length).to eq(document.pages.length)
      expect(stream.fragments.first.break_kind).to eq('page')
      expect(stream.fragments.last.break_kind).to eq('none')
      expect(stream.fragments.first.item_range).to eq([0, document.pages.first.regions.first.items.length])
    end

    it 'is deterministic across emissions' do
      style = layout.resolve_style(:body)
      first = Arrolio::Psm::Serializer.to_json(emit_for([text_flowable('Determinism', style)]))
      second = Arrolio::Psm::Serializer.to_json(emit_for([text_flowable('Determinism', style)]))

      expect(first).to eq(second)
      expect(first).to include('"schema": "arrolio.psm"')
    end

    it 'records a typed diagnostic for an unsupported box kind' do
      region = Arrolio::Output::Region.new(
        name: :body, x: 0, y: 0, width: 100, height: 100,
        placed_boxes: [Arrolio::Output::PlacedBox.new(x: 0, y: 0, width: 10, height: 10,
                                                      kind: :mystery, data: {})]
      )
      page = Arrolio::Output::Page.new(number: 1, template_name: :body,
                                       page_size: [100, 100], regions: { body: region })
      document = described_class.emit([page])

      expect(document.diagnostics.map(&:code)).to eq(['ARO-PSM-003'])
      expect(SchemaValidator.errors('psm', Arrolio::Psm::Serializer.to_h(document))).to eq([])
    end

    it 'emits anchors for heading content ids' do
      style = layout.resolve_style(:body)
      heading = Arrolio::Flowables::HeadingFlowable.new('Scope', level: 1, id: 'sec-1', style: style)
      document = emit_for([heading])
      anchor = document.anchors.first

      expect(document.anchors.length).to eq(1)
      expect(anchor.source.node).to eq('sec-1')
      expect(anchor.source.offset_range).to eq([0, 5])
      expect(anchor.kind).to eq('structure')
      expect(anchor.page).to eq(1)
      expect(anchor.box_id).to eq(document.pages.first.regions.first.items.first.id)
      expect(SchemaValidator.errors('psm', Arrolio::Psm::Serializer.to_h(document))).to eq([])
    end

    it 'emits the page character grid from the layout spec' do
      grid_layout = Arrolio::LayoutSpec::Loader.load(<<~YAML)
        default_page_template: body
        page_templates:
          body:
            page_size: A4
            margins: { all: 50 }
            character_grid:
              char_pitch: 11
              line_pitch: 18
              chars_per_line: 40
              lines_per_page: 30
        styles:
          body: { font_name: Times-Roman, font_size: 11 }
      YAML
      style = grid_layout.resolve_style(:body)
      engine = Arrolio::Engine::Paged.new(layout_spec: grid_layout,
                                          flowables: [text_flowable('Grid', style)])
      engine.layout
      document = engine.to_psm
      grid = document.pages.first.character_grid

      expect(grid).not_to be_nil
      expect(grid.char_pitch).to eq(11.0)
      expect(grid.line_pitch).to eq(18.0)
      expect(grid.chars_per_line).to eq(40)
      expect(grid.lines_per_page).to eq(30)
      expect(SchemaValidator.errors('psm', Arrolio::Psm::Serializer.to_h(document))).to eq([])
    end

    it 'emits footnote regions and a footnote stream' do
      document = described_class.emit([footnote_page(sample_footnote)], layout_spec: layout)
      footnote_region = document.pages.first.regions.find { |r| r.name == 'footnote' }

      expect(footnote_region).not_to be_nil
      expect(footnote_region.items).to all(be_a(Arrolio::Psm::TextBlock))
      expect(document.streams.map(&:flow)).to eq(['body', 'footnote', 'annotation'])
      footnote_stream = document.streams.find { |stream| stream.flow == 'footnote' }
      expect(footnote_stream.fragments.first.region).to eq('footnote')
      annotation_stream = document.streams.find { |stream| stream.flow == 'annotation' }
      expect(annotation_stream.fragments.first.region).to eq('footnote')
      expect(annotation_stream.fragments.first.item_range).to eq([0, 1])
      note = document.structure.children.find { |node| node.role == 'Note' }
      expect(note).not_to be_nil
      expect(SchemaValidator.errors('psm', Arrolio::Psm::Serializer.to_h(document))).to eq([])
    end

    it 'emits a placed annotation and anchor for each footnote' do
      document = described_class.emit([footnote_page(sample_footnote)], layout_spec: layout)
      annotation = document.annotations.first
      anchor = document.anchors.find { |a| a.id == 'anchor-fn-1-1' }

      expect(annotation).to be_a(Arrolio::Psm::PlacedAnnotation)
      expect(annotation.annotation).to eq('fn-1')
      expect(annotation.kind).to eq('footnote')
      expect(annotation.lane).to eq('annotation')
      expect(annotation.anchor).to eq('anchor-fn-1-1')
      expect(annotation.rect.y).to be > 600
      expect([anchor.kind, anchor.source.node]).to eq(['annotation', 'fn-1'])
    end

    it 'uses the footnote lane from annotation_lanes when configured' do
      lane_layout = Arrolio::LayoutSpec::Loader.load(<<~YAML)
        default_page_template: body
        page_templates:
          body: { page_size: A4, margins: { all: 50 } }
        styles:
          body: { font_name: Times-Roman, font_size: 11 }
        annotation_lanes:
          footnote:
            lane: margin
            collision: stack
      YAML
      footnote = sample_footnote(id: 'fn-2', marker: '*')
      document = described_class.emit([footnote_page(footnote)], layout_spec: lane_layout)

      expect(document.annotations.first.lane).to eq('margin')
    end
  end
end
