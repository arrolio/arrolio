# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Arrolio::Native do
  let(:root) { File.expand_path('../..', __dir__) }
  let(:flavor_dir) { File.join(root, 'spec/fixtures/flavors/sample') }
  let(:sample_xml) { File.read(File.join(root, '.github/scripts/fixtures/sample.xml')) }

  describe Arrolio::Native::Flavor do
    it 'loads a flavor directory into an immutable value object' do
      flavor = described_class.load(flavor_dir)
      expect(flavor).to be_frozen
      expect(flavor.name).to eq('sample')
      expect(flavor.layout_spec).not_to be_empty
      expect(flavor.adapter_rules).not_to be_empty
      expect(flavor.flow_rules).not_to be_empty
    end

    it 'compares by value' do
      first = described_class.load(flavor_dir, name: 'sample')
      second = described_class.new(
        name: 'sample',
        layout_spec: File.read(File.join(flavor_dir, 'layout_spec.yml')),
        adapter_rules: File.read(File.join(flavor_dir, 'adapter_rules.yml')),
        flow_rules: File.read(File.join(flavor_dir, 'flow_rules.yml'))
      )
      expect(first).to eq(second)
      expect(first.eql?(second)).to be(true)
      expect(first.hash).to eq(second.hash)
    end
  end

  describe Arrolio::Native::Metadata do
    it 'exposes known fields and extras as entries' do
      metadata = described_class.new(title: 'Sample', lang: 'en', edition: '1')
      expect(metadata.entries).to eq(
        'title' => 'Sample', 'lang' => 'en', 'edition' => '1'
      )
      expect(described_class.new.entries).to eq({})
    end
  end

  describe Arrolio::Native::Pipeline do
    it 'stores the flavor and frozen options' do
      flavor = Arrolio::Native::Flavor.load(flavor_dir)
      pipeline = described_class.new(flavor, strict: true, conformance: :pdfa4)
      expect(pipeline.flavor).to eq(flavor)
      expect(pipeline.options).to eq(strict: true, conformance: :pdfa4)
      expect(pipeline).to be_frozen
      expect(pipeline.options).to be_frozen
    end
  end

  describe 'native engine' do
    before do
      skip 'native extension unavailable' unless described_class.available?
    end

    let(:flavor) { Arrolio::Native::Flavor.load(flavor_dir) }

    it 'produces the JSON artifacts' do
      expect(described_class.version).not_to be_empty
      expect(described_class.layout_json(sample_xml, flavor)).to include('"schema": "arrolio.psm"')
      expect(described_class.pps_json(sample_xml, flavor)).to include('arrolio.pps')
      expect(described_class.diagnostics_json(sample_xml, flavor)).to include('arrolio.diagnostics')
      expect(described_class.content_json(sample_xml, flavor)).to include('arrolio.content')
    end

    it 'renders pdf, svg, html and epub' do
      expect(described_class.render_pdf(sample_xml, flavor).b).to start_with('%PDF-')
      expect(described_class.render_svg_pages(sample_xml, flavor).first).to include('<svg')
      expect(described_class.render_html(sample_xml, flavor)).to include('<html')
      expect(described_class.render_epub(sample_xml, flavor).b).to start_with('PK')
    end

    it 'accepts a flavor directory path' do
      expect(described_class.layout_json(sample_xml, flavor_dir)).to include('arrolio.psm')
    end

    it 'applies metadata and conformance options' do
      metadata = Arrolio::Native::Metadata.new(title: 'Sample', lang: 'en')
      pdf = described_class.render_pdf(sample_xml, flavor, metadata: metadata, conformance: :pdfa4)
      expect(pdf.b).to start_with('%PDF-')
      expect(pdf.b).to include('pdfaid')
    end

    it 'reuses bound options through Pipeline' do
      metadata = Arrolio::Native::Metadata.new(title: 'Sample')
      pipeline = Arrolio::Native::Pipeline.new(flavor, metadata: metadata)
      expect(pipeline.layout_json(sample_xml)).to eq(
        described_class.layout_json(sample_xml, flavor, metadata: metadata)
      )
      expect(pipeline.pps_json(sample_xml)).to include('arrolio.pps')
      expect(pipeline.diagnostics_json(sample_xml)).to include('arrolio.diagnostics')
      expect(pipeline.content_json(sample_xml)).to include('arrolio.content')
      expect(pipeline.render_pdf(sample_xml).b).to start_with('%PDF-')
      expect(pipeline.render_svg_pages(sample_xml).first).to include('<svg')
      expect(pipeline.render_html(sample_xml)).to include('<html')
      expect(pipeline.render_epub(sample_xml).b).to start_with('PK')
    end

    it 'rejects invalid flavor and metadata arguments' do
      expect { described_class.layout_json(sample_xml, 42) }.to raise_error(ArgumentError)
      expect { described_class.layout_json(sample_xml, flavor, metadata: [1]) }
        .to raise_error(ArgumentError)
      expect { described_class.layout_json(sample_xml, '/nonexistent/arrolio-flavor') }
        .to raise_error(RuntimeError)
    end

    it 'runs the model-language helpers' do
      expect(described_class.detect_dialect("psm\n")).to eq('psm')
      summary = described_class.validate_json(
        '{"schema":"arrolio.content","schema_version":"0.1.0","meta":{},"body":[]}'
      )
      expect(summary).to include('"kind":"content"')
    end
  end
end
