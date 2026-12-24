# frozen_string_literal: true

require 'spec_helper'
require 'stringio'

WINDOWS_PLATFORM = /mingw|mswin|windows/.match?(Gem::Platform.local.os)

# Ractor conformance (#145).
#
# After `require 'arrolio'` (which resolves the autoload tree on the main
# Ractor), the public API runs inside a non-main Ractor with no setup or
# publish step. Mutable state lives in a per-Ractor Context; read-only
# content is frozen and shareable. Main-Ractor state never leaks into
# workers, and main-Ractor-only dependencies (REXML, Pdfrb, Fontisan, Mml)
# surface a RactorContractError from their entry points.
RSpec.describe 'Ractor conformance',
               if: RUBY_ENGINE == 'ruby' && defined?(Ractor) && !WINDOWS_PLATFORM do
  let(:root) { File.expand_path('../..', __dir__) }
  let(:sample_xml) { File.read(File.join(root, '.github/scripts/fixtures/sample.xml')) }
  let(:sample_flavor_dir) { File.join(root, 'spec/fixtures/flavors/sample') }

  describe 'public API inside Ractor.new, no setup step' do
    it 'measures AFM text through its own Context' do
      expected = Arrolio::GlyphMeasurer.new(font_name: 'Helvetica')
                                       .width_of_string('Hello', font_size: 12)
      width = ractor_value(Ractor.new do
        Arrolio::GlyphMeasurer.new(font_name: 'Helvetica')
                              .width_of_string('Hello', font_size: 12)
      end)

      expect(width).to eq(expected)
    end

    it 'reads the shared diagnostic registry' do
      known = ractor_value(Ractor.new { Arrolio::Diagnostics.known?('ARO-ENGINE-003') })
      expect(known).to be(true)
    end

    it 'measures non-ASCII AFM text through the shared glyph-name table' do
      text = 'Héllo €'
      expected = Arrolio::GlyphMeasurer.new(font_name: 'Helvetica')
                                       .width_of_string(text, font_size: 12)
      width = ractor_value(Ractor.new(text) do |sample|
        Arrolio::GlyphMeasurer.new(font_name: 'Helvetica')
                              .width_of_string(sample, font_size: 12)
      end)

      expect(width).to eq(expected)
    end

    it 'uses a LayoutSpec loaded on the main Ractor as read-only content' do
      spec = Arrolio::LayoutSpec::Loader.load(<<~YAML)
        page_templates:
          A4:
            size: [210mm, 297mm]
            regions: {}
        default_page_template: A4
        styles:
          body: {font_name: Times-Roman}
        flows: {}
      YAML
      font_name = ractor_value(Ractor.new(spec) { |layout| layout.resolve_style('body').font_name })

      expect(Ractor.shareable?(spec)).to be(true)
      expect(font_name).to eq('Times-Roman')
    end

    it 'reads global content lazily registered on the main Ractor' do
      Arrolio::Global.load(:ractor_probe) { { 'codes' => ['a', 'b'] } }
      value = ractor_value(Ractor.new { Arrolio::Global[:ractor_probe] })

      expect(value).to eq('codes' => ['a', 'b'])
    ensure
      Arrolio::Global.reset!
    end

    it 'parses the model language with its own artifact cache' do
      source = 'psm "0.1.0" { document: {title: "T", lang: "en", direction: ltr} ' \
               'pages: [] streams: [] anchors: [] ' \
               'structure: structure {id: "s", role: "Document", namespace: SSN_2_0, children: []} ' \
               'annotations: [] diagnostics: [] }'
      version = ractor_value(Ractor.new(source) do |text|
        Arrolio::ModelLanguage.parse_document(text).version
      end)

      expect(version).to eq('0.1.0')
    end

    it 'reuses the artifact the main Ractor published instead of re-parsing it' do
      Arrolio::Global.reset!
      # A fresh main-Ractor Context misses its cache and publishes the artifact.
      Arrolio::Context.isolated { Arrolio::ModelLanguage::Parser.artifact }
      shared = ractor_value(Ractor.new do
        Arrolio::ModelLanguage::Parser.artifact(context: Arrolio::Context.new)
                       .equal?(Arrolio::Global[:model_language_artifact])
      end)

      expect(shared).to be(true)
    ensure
      Arrolio::Global.reset!
    end

    it 'parses with a private artifact when the main Ractor never loaded it' do
      Arrolio::Global.reset!
      source = 'psm "0.1.0" { document: {title: "T", lang: "en", direction: ltr} ' \
               'pages: [] streams: [] anchors: [] }'
      version = ractor_value(Ractor.new(source) do |text|
        Arrolio::ModelLanguage.parse_document(text).version
      end)

      expect(version).to eq('0.1.0')
      expect(Arrolio::Global).not_to be_key(:model_language_artifact)
    ensure
      Arrolio::Global.reset!
    end

    it 'builds a Context that is complete on its own' do
      shape = ractor_value(Ractor.new do
        context = Arrolio::Context.new
        [context.logger.level_name, context.metrics.ttf_paths.empty?,
         context.artifacts.class.name].join('|')
      end)

      expect(shape).to eq('warn|true|Arrolio::Context::Artifacts')
    end

    it 'renders through the stateless native engine' do
      skip 'native extension unavailable' unless Arrolio::Native.available?

      xml = Ractor.make_shareable(sample_xml)
      flavor = Arrolio::Native::Flavor.load(sample_flavor_dir)
      head = ractor_value(Ractor.new(xml, flavor) do |doc, fl|
        Arrolio::Native.render_pdf(doc, fl).byteslice(0, 5)
      end)

      expect(head).to eq('%PDF-')
    end
  end

  describe 'main-Ractor state does not leak into workers' do
    it 'keeps logger level and font registrations per Ractor' do
      main_level = nil
      main_paths = nil
      worker_view = nil

      Arrolio::Context.isolated do
        Arrolio::Logger.level = :debug
        Arrolio::FontMetrics::Registry.register_ttf('RactorProbe', '/nonexistent.ttf')
        main_level = Arrolio::Logger.level_name
        main_paths = Arrolio::FontMetrics::Registry.ttf_paths.key?('RactorProbe')
        worker_view = ractor_value(Ractor.new do
          [Arrolio::Logger.level_name,
           Arrolio::FontMetrics::Registry.ttf_paths.key?('RactorProbe')].join('|')
        end)
      end

      expect(main_level).to eq(:debug)
      expect(main_paths).to be(true)
      expect(worker_view).to eq('warn|false')
    end

    it 'does not receive worker registrations in the main Ractor' do
      ractor_value(Ractor.new do
        Arrolio::FontMetrics::Registry.register_ttf('WorkerProbe', '/nonexistent.ttf')
      end)

      expect(Arrolio::FontMetrics::Registry.ttf_paths.key?('WorkerProbe')).to be(false)
    end
  end

  describe 'main-Ractor-only dependencies surface a contract error' do
    it 'raises RactorContractError for REXML-backed XML conversion' do
      xml = Ractor.make_shareable(sample_xml)
      message = ractor_value(Ractor.new(xml) do |doc|
        Arrolio::GenericAdapter.new(rules: {}, layout_spec: nil).convert(doc)
        'no error'
      rescue Arrolio::RactorContractError => e
        e.message
      end)

      expect(message).to include('cannot run in a non-main Ractor').and include('REXML')
    end

    it 'raises RactorContractError for PDF rendering' do
      message = ractor_value(Ractor.new do
        Arrolio::Renderer::Pdf.new.render([], io: StringIO.new)
        'no error'
      rescue Arrolio::RactorContractError => e
        e.message
      end)

      expect(message).to include('cannot run in a non-main Ractor').and include('Pdfrb')
    end

    it 'raises RactorContractError for global registrations from a worker' do
      message = ractor_value(Ractor.new do
        Arrolio::Global.register(:worker_probe, 1)
        'no error'
      rescue Arrolio::RactorContractError => e
        e.message
      end)

      expect(message).to include('cannot run in a non-main Ractor').and include('Global.register')
    end

    it 'raises RactorContractError for a lazy global the main Ractor never loaded' do
      message = ractor_value(Ractor.new do
        Arrolio::Global.load(:never_registered_probe) { 1 }
        'no error'
      rescue Arrolio::RactorContractError => e
        e.message
      end)

      expect(message).to include('cannot run in a non-main Ractor').and include('Global.register')
    end

    it 'raises RactorContractError for flavor registrations from a worker' do
      message = ractor_value(Ractor.new do
        Arrolio::Flavor::Registry.register(:worker_probe, Class.new)
        'no error'
      rescue Arrolio::RactorContractError => e
        e.message
      end)

      expect(message).to include('cannot run in a non-main Ractor').and include('Flavor::Registry.register')
    end
  end
end
