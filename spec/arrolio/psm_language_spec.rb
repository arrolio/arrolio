# frozen_string_literal: true

require 'spec_helper'
require 'json'

RSpec.describe Arrolio::Psm::Language do
  let(:fixture_path) { File.expand_path('../../schemas/fixtures/psm/valid-minimal.json', __dir__) }
  let(:document) { described_class.from_h(JSON.parse(File.read(fixture_path))) }
  let(:text) { described_class.print(document) }

  def parse_error(source)
    described_class.parse(source)
    nil
  rescue Arrolio::LanguageError => e
    e
  end

  def minimal_source(items = 'text_block { id: "b", rect: rect(0, 0, 1, 1), lines: [] }')
    <<~PSM
      psm "0.1.0" {
        document: {title: "T", lang: "en", direction: ltr}
        pages: [
          page {
            number: 1
            page_master: "body"
            media_box: rect(0, 0, 10, 10)
            regions: [
              region {name: "body", rect: rect(0, 0, 10, 10), items: [#{items}]}
            ]
          }
        ]
        streams: []
        anchors: []
        structure: structure {id: "s", role: "Document", namespace: SSN_2_0, children: []}
        annotations: []
        diagnostics: []
      }
    PSM
  end

  def shapes_document
    rect = Arrolio::Psm::Rect.new(x: 1.0, y: 2.0, width: 30.0, height: 12.0)
    path = [
      Arrolio::Psm::PathCommand.new(op: 'M', points: [[0.0, 0.0]]),
      Arrolio::Psm::PathCommand.new(op: 'C', points: [[1.0, 2.0], [3.0, 4.0], [5.0, 6.0]]),
      Arrolio::Psm::PathCommand.new(op: 'Z', points: nil)
    ]
    group = Arrolio::Psm::Group.new(
      id: 'group-1', rect: rect,
      children: [
        Arrolio::Psm::Image.new(
          id: 'image-1', role: 'figure', rect: rect,
          image: Arrolio::Psm::ImageRef.new(resource: 'assets/fig.png', alt: 'Figure',
                                            width: 100.0, height: 50.0)
        ),
        Arrolio::Psm::Path.new(
          id: 'path-1', rect: rect, path: path,
          style: { 'color' => '#000000', 'stroke_width' => 0.5 }
        )
      ]
    )
    Arrolio::Psm::LayoutDocument.new(
      document: Arrolio::Psm::DocumentInfo.new(title: 'Shapes', lang: 'en', direction: 'ltr'),
      pages: [Arrolio::Psm::Page.new(
        number: 1, page_master: 'body',
        media_box: Arrolio::Psm::Rect.new(x: 0.0, y: 0.0, width: 100.0, height: 200.0),
        regions: [Arrolio::Psm::Region.new(
          name: 'body',
          rect: Arrolio::Psm::Rect.new(x: 0.0, y: 0.0, width: 100.0, height: 200.0),
          items: [group]
        )]
      )],
      streams: [], anchors: [],
      structure: Arrolio::Psm::StructNode.new(
        id: 'struct-root', role: 'Document', namespace: 'SSN_2_0',
        children: [Arrolio::Psm::BoxRef.new(box_id: 'group-1')]
      ),
      annotations: [], diagnostics: []
    )
  end

  describe '.parse and .print' do
    it 'round-trips the minimal fixture through canonical text' do
      parsed = described_class.parse(text)

      expect(parsed).to eq(document)
      expect(described_class.print(parsed)).to eq(text)
      expect(Arrolio::Psm::Serializer.to_h(parsed)).to eq(Arrolio::Psm::Serializer.to_h(document))
    end

    it 'prints canonical PSM syntax with bare enum words' do
      expect(text).to start_with("psm \"0.1.0\" {\n")
      expect(text).to include('text_block {')
      expect(text).to include('text_run {')
      expect(text).to include('rect(72.0, 72.0, 451.28, 697.89)')
      expect(text).to include('direction: ltr')
      expect(text).to include('align: left')
      expect(text).to include('namespace: SSN_2_0')
      expect(text).to include('character_grid: grid(11.0, 18.0, 40, 30)')
    end

    it 'accepts # and // line comments' do
      annotated = "# leading comment\n// another comment\n#{text}"
      expect(described_class.parse(annotated)).to eq(document)
    end

    it 'canonicalizes quoted enum words and optional commas' do
      source = minimal_source.gsub('direction: ltr', 'direction: "ltr"')
                            .gsub('namespace: SSN_2_0', 'namespace: "SSN_2_0"')
      printed = described_class.print(described_class.parse(source))

      expect(printed).to include('direction: ltr')
      expect(printed).to include('namespace: SSN_2_0')
      expect(described_class.parse(printed)).to eq(described_class.parse(source))
    end

    it 'round-trips group, image, path and box_ref shapes' do
      model = shapes_document
      printed = described_class.print(model)

      expect(printed).to include('group {')
      expect(printed).to include('box_ref {')
      expect(printed).to include('C(1.0, 2.0, 3.0, 4.0, 5.0, 6.0)')
      expect(printed).to include('Z()')
      expect(described_class.parse(printed)).to eq(model)
    end

    it 'rejects PSM box forms the Ruby model cannot represent' do
      items = 'inline_box { id: "b", rect: rect(0, 0, 1, 1) }'
      error = parse_error(minimal_source(items))

      expect(error.message).to include('inline_box')
      expect(error.message).to include('not supported')
    end
  end

  describe 'error handling' do
    it 'rejects the wrong dialect' do
      error = parse_error("pps \"0.1.0\" {\n}\n")

      expect(error).to be_a(Arrolio::LayoutError)
      expect(error.message).to include('expected `psm` dialect')
    end

    it 'reports malformed syntax with line and column' do
      error = parse_error("psm \"0.1.0\" {\n  document: {\n")

      expect(error).to be_a(Arrolio::LayoutError)
      expect(error.message).to match(/line \d+, column \d+: expected/)
      expect(error.line).to be >= 2
      expect(error.column).to be >= 1
    end

    it 'rejects unknown root fields' do
      broken = text.sub("psm \"0.1.0\" {\n", "psm \"0.1.0\" {\n  bogus: 1\n")
      expect(parse_error(broken).message).to include('unknown field `bogus`')
    end

    it 'rejects unknown forms and constructors' do
      unknown_form = parse_error(text.sub('page {', 'bogus {'))
      expect(unknown_form.message).to include('unknown PSM form `bogus`')

      unknown_ctor = parse_error(text.sub('rect(72.0, 72.0, 451.28, 697.89)', 'blob(72, 72)'))
      expect(unknown_ctor.message).to include('unknown constructor `blob`')
    end

    it 'rejects unknown fields inside forms and missing required fields' do
      bad_page = text.sub('      page_master: "body"',
                          "      bogus: 1\n      page_master: \"body\"")
      expect(parse_error(bad_page).message).to include('unknown field `bogus`')

      missing = parse_error("psm \"0.1.0\" {\n  pages: []\n}\n")
      expect(missing.message).to include('missing required field `document`')
    end

    it 'rejects trailing tokens and unsupported schema versions' do
      trailing = parse_error("psm \"0.1.0\" {\n}\nextra\n")
      expect(trailing.message).to include('expected')
      expect(trailing.line).to eq(3)

      versioned = parse_error(text.sub('psm "0.1.0"', 'psm "9.9.9"'))
      expect(versioned.message).to include('unsupported PSM schema version `9.9.9`')
    end

    it 'rejects constructor arity and argument type errors' do
      arity = parse_error(text.sub('rect(72.0, 72.0, 451.28, 697.89)', 'rect(72.0, 72.0, 451.28)'))
      expect(arity.message).to include('`rect` expects 4 arguments, got 3')

      typed = parse_error(text.sub('rect(72.0, 72.0, 451.28, 697.89)',
                                   'rect(72, 72, "wide", 697.89)'))
      expect(typed.message).to include('`rect` expects numeric arguments')
    end
  end

  describe 'OIML r060/1 layout PSM' do
    let(:fixture) do
      File.expand_path('~/src/mn/mn-samples-oiml/_site/documents/r060/1/document.presentation.xml')
    end
    let(:sources) { File.expand_path('~/src/mn/mn-samples-oiml/sources/r060/1') }
    let(:flavor_dir) { File.expand_path('../../flavors/oiml', __dir__) }

    it 'prints and reparses the emitted PSM without loss' do
      skip 'OIML fixture not present' unless File.exist?(fixture)

      emitted = Arrolio::ConfigDrivenPipeline.layout_psm(
        File.read(fixture), flavor_dir: flavor_dir, input_path: fixture,
                            extra_image_dirs: [sources]
      )
      printed = described_class.print(emitted)
      parsed = described_class.parse(printed)

      expect(parsed).to eq(emitted)
      expect(described_class.print(parsed)).to eq(printed)
      expect(emitted.pages.length).to eq(28)
    end
  end
end
