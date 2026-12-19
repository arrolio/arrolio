# frozen_string_literal: true

require 'spec_helper'
require_relative '../../../scripts/schema_validator'

RSpec.describe Arrolio::Frontend::Fo::Compiler do
  let(:xml) do
    <<~XML
      <fo:root xmlns:fo="http://www.w3.org/1999/XSL/Format">
        <fo:layout-master-set>
          <fo:simple-page-master master-name="A4" page-width="210mm"
                                 page-height="297mm" margin="20mm">
            <fo:region-body margin-top="10mm"/>
            <fo:region-before extent="12mm"/>
            <fo:region-after extent="8mm"/>
          </fo:simple-page-master>
        </fo:layout-master-set>
        <fo:page-sequence master-reference="A4">
          <fo:flow flow-name="xsl-region-body">
            <fo:block font-family="Times-Roman" font-size="10pt"
                      text-align="justify" space-before="6pt">
              Hello <fo:inline font-size="8pt">world</fo:inline>.
            </fo:block>
            <fo:block hyphenate="true">Unsupported property here.</fo:block>
            <fo:table><fo:table-row/></fo:table>
          </fo:flow>
        </fo:page-sequence>
      </fo:root>
    XML
  end

  let(:result) { described_class.new.compile(xml) }
  let(:mm) { Arrolio::LayoutSpec::Loader::MM_TO_PT }

  it 'compiles page masters, margins, regions and page sizes into a LayoutSpec' do
    template = result.layout_spec.page_template(:A4)

    expect(template.width).to be_within(0.01).of(210 * mm)
    expect(template.height).to be_within(0.01).of(297 * mm)
    expect(template.margins[:top]).to be_within(0.01).of(30 * mm)
    expect(template.margins[:left]).to be_within(0.01).of(20 * mm)
    expect(template.region_extents[:before]).to be_within(0.01).of(12 * mm)
    expect(template.region_extents[:after]).to be_within(0.01).of(8 * mm)
    expect(result.layout_spec.default_page_template).to eq(:A4)
  end

  it 'compiles blocks and inlines into styled flowables in document order' do
    flowable = result.flowables.first

    expect(result.flowables.length).to eq(2)
    expect(flowable).to be_a(Arrolio::Flowables::TextFlowable)
    expect(flowable.style.font_name).to eq('Times-Roman')
    expect(flowable.style.font_size).to eq(10.0)
    expect(flowable.style.align).to eq(:justify)
    expect(flowable.style.margin_top).to eq(6.0)
  end

  it 'compiles inline runs with inherited styles' do
    flowable = result.flowables.first

    expect(flowable.runs.map(&:text)).to eq(['Hello ', 'world', '.'])
    expect(flowable.runs[1].style.font_size).to eq(8.0)
    expect(flowable.runs[1].style.font_name).to eq('Times-Roman')
  end

  it 'records typed diagnostics for unsupported properties and elements' do
    expect(result.diagnostics.map(&:code)).to eq(['ARO-FO-002', 'ARO-FO-001'])
    expect(result.diagnostics.first.message).to include('hyphenate')
    expect(result.diagnostics.first.source['stage']).to eq('frontend-fo')
    expect(result.diagnostics.last.message).to include('fo:table')
    expect(result.diagnostics.first.source['path']).to include('/fo:flow/fo:block')
  end

  it 'lays out the compiled flowables into a schema-valid PSM' do
    engine = Arrolio::Engine::Paged.new(layout_spec: result.layout_spec,
                                        flowables: result.flowables)
    engine.layout
    document = engine.to_psm
    hash = Arrolio::Psm::Serializer.to_h(document)

    expect(document.pages.length).to be >= 1
    expect(SchemaValidator.errors('psm', hash)).to eq([])
  end

  it 'is deterministic across compiles' do
    second = described_class.new.compile(xml)

    expect(second.layout_spec).to eq(result.layout_spec)
    expect(second.flowables.length).to eq(result.flowables.length)
    expect(second.diagnostics.map(&:code)).to eq(result.diagnostics.map(&:code))
  end

  it 'diagnoses vendor extension elements and attributes as ARO-FO-003' do
    extended = <<~XML
      <fo:root xmlns:fo="http://www.w3.org/1999/XSL/Format" xmlns:fox="urn:fop">
        <fo:layout-master-set>
          <fo:simple-page-master master-name="A4" page-width="210mm" page-height="297mm">
            <fo:region-body/>
          </fo:simple-page-master>
        </fo:layout-master-set>
        <fo:page-sequence master-reference="A4">
          <fo:flow flow-name="xsl-region-body">
            <fo:block fox:shrink-to-fit="true">Body</fo:block>
            <fox:destination internal-destination="x"/>
          </fo:flow>
        </fo:page-sequence>
      </fo:root>
    XML
    compiled = described_class.new.compile(extended)

    expect(compiled.diagnostics.map(&:code)).to eq(['ARO-FO-003', 'ARO-FO-003'])
    expect(compiled.diagnostics.map(&:message).join(' ')).to include('shrink-to-fit')
    expect(compiled.diagnostics.map(&:message).join(' ')).to include('fox:destination')
  end

  it 'rejects a document whose root is not fo:root' do
    expect { described_class.new.compile('<html/>') }
      .to raise_error(Arrolio::LayoutError, /fo:root/)
  end
end
