# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Arrolio::Frontend::Css::Compiler do
  let(:css) do
    <<~CSS
      /* base page */
      @page {
        size: A4;
        margin: 20mm;
        margin-top: 30mm;
        @top-center { content: "Title"; }
      }
      @page cover { size: 148mm 210mm; }
      @page :first { margin: 0; }
      @font-face { font-family: "X"; }
      p {
        font-family: "Times-Roman";
        font-size: 10pt;
        color: #222222;
        text-align: justify;
        margin-top: 6pt;
        line-height: 1.4;
      }
      h1 { font-size: 16pt; break-before: page; text-decoration: underline; }
      a:hover { color: red; }
      div { background: red; }
    CSS
  end

  let(:result) { described_class.new.compile(css) }
  let(:mm) { Arrolio::LayoutSpec::Loader::MM_TO_PT }

  it 'compiles @page rules into named page templates' do
    spec = result.layout_spec

    expect(spec.default_page_template).to eq(:body)
    expect(spec.page_templates.keys).to contain_exactly(:body, :cover)
  end

  it 'maps @page size and margins onto the page template' do
    body = result.layout_spec.page_template(:body)
    cover = result.layout_spec.page_template(:cover)

    expect(body.width).to be_within(0.01).of(210 * mm)
    expect(body.margins[:top]).to be_within(0.01).of(30 * mm)
    expect(body.margins[:left]).to be_within(0.01).of(20 * mm)
    expect(cover.width).to be_within(0.01).of(148 * mm)
    expect(cover.height).to be_within(0.01).of(210 * mm)
  end

  it 'compiles style rules into layout styles' do
    style = result.layout_spec.resolve_style(:p)

    expect(style.font_name).to eq('Times-Roman')
    expect(style.font_size).to eq(10.0)
    expect(style.fill_color).to eq('#222222')
    expect(style.align).to eq(:justify)
    expect(style.margin_top).to eq(6.0)
    expect(style.line_spacing).to eq(1.4)
  end

  it 'maps break and decoration properties' do
    style = result.layout_spec.resolve_style(:h1)

    expect(style.font_size).to eq(16.0)
    expect(style.page_break_before).to be(true)
    expect(style.underline).to be(true)
  end

  it 'records typed diagnostics for unsupported at-rules, selectors and properties' do
    codes = result.diagnostics.map(&:code)

    expect(codes).to eq(['ARO-CSS-002', 'ARO-CSS-003', 'ARO-CSS-002',
                         'ARO-CSS-003', 'ARO-CSS-001'])
    messages = result.diagnostics.map(&:message).join("\n")
    expect(messages).to include('@top-center')
    expect(messages).to include(':first')
    expect(messages).to include('@font-face')
    expect(messages).to include('a:hover')
    expect(messages).to include('background')
    expect(result.diagnostics.first.source['stage']).to eq('frontend-css')
  end

  it 'defaults to an A4 body template when no @page rule is present' do
    defaulted = described_class.new.compile('p { font-size: 11pt; }')
    template = defaulted.layout_spec.page_template(:body)

    expect(defaulted.layout_spec.default_page_template).to eq(:body)
    expect(template.width).to be_within(0.01).of(210 * mm)
    expect(template.margins[:left]).to eq(72.0)
    expect(defaulted.layout_spec.resolve_style(:p).font_size).to eq(11.0)
  end

  it 'is deterministic across compiles' do
    second = described_class.new.compile(css)

    expect(second.layout_spec).to eq(result.layout_spec)
    expect(second.diagnostics.map(&:code)).to eq(result.diagnostics.map(&:code))
  end
end
