# frozen_string_literal: true

require 'spec_helper'
require 'stringio'

WINDOWS_PLATFORM = /mingw|mswin|windows/.match?(Gem::Platform.local.os)

# Ractor conformance (#145, #159).
#
# After `require 'arrolio'` (which resolves the autoload tree on the main
# Ractor), the public API runs inside a non-main Ractor with no setup or
# publish step. Mutable state lives in a per-Ractor Context; read-only
# content is frozen and shareable. Main-Ractor state never leaks into
# workers, the whole pure-Ruby pipeline (REXML adapter, Eikogram::Pdf
# renderer, Fontisan metrics/embedding, Mml MathML) runs in a worker on the
# current dependency floors, and the registration APIs surface a
# RactorContractError from a worker.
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

  describe 'the pure-Ruby pipeline runs inside a worker' do
    let(:pipeline_xml) do
      <<~XML
        <?xml version="1.0" encoding="UTF-8"?>
        <metanorma xmlns="https://www.metanorma.org/ns/standoc" type="presentation">
          <bibdata type="standard">
            <title language="en" type="main">Worker pipeline</title>
            <docidentifier>TEST 1</docidentifier>
            <edition>1</edition>
          </bibdata>
          <sections>
            <clause id="c1">
              <fmt-title depth="1"><semx element="title">Introduction</semx></fmt-title>
              <p>Hello, world.</p>
            </clause>
          </sections>
        </metanorma>
      XML
    end

    it 'converts the XML (REXML), lays it out and renders byte-identical PDFs' do
      main_io = StringIO.new
      Arrolio::ConfigDrivenPipeline.render(pipeline_xml, io: main_io, flavor_dir: sample_flavor_dir)
      worker_pdf = ractor_value(Ractor.new(pipeline_xml, sample_flavor_dir) do |xml, flavor_dir|
        io = StringIO.new
        Arrolio::ConfigDrivenPipeline.render(xml, io: io, flavor_dir: flavor_dir)
        io.string
      end)

      # The document carries no render-time stamps, so the worker's output
      # is the main Ractor's output, byte for byte.
      expect(worker_pdf).to eq(main_io.string)
      expect(worker_pdf).to start_with('%PDF-')
    end

    it 'renders the same document to the same bytes on repeated renders' do
      renders = Array.new(2) do
        io = StringIO.new
        Arrolio::ConfigDrivenPipeline.render(pipeline_xml, io: io, flavor_dir: sample_flavor_dir)
        io.string
      end

      expect(renders.uniq.size).to eq(1)
    end

    it 'parses once on the main Ractor and fans the shareable Document out to workers' do
      document = Arrolio::ConfigDrivenPipeline.new(flavor_dir: sample_flavor_dir).parse(pipeline_xml)
      expect(Ractor.shareable?(document)).to be(true)

      xml_io = StringIO.new
      Arrolio::ConfigDrivenPipeline.render(pipeline_xml, io: xml_io, flavor_dir: sample_flavor_dir)

      jobs = [[document, sample_flavor_dir]] * 3
      pdfs = Arrolio::Parallel.map(jobs, workers: 2) do |doc, flavor_dir|
        io = StringIO.new
        Arrolio::ConfigDrivenPipeline.new(flavor_dir: flavor_dir).render(doc, io: io)
        io.string
      end

      expect(pdfs.uniq.size).to eq(1)
      expect(pdfs.first).to eq(xml_io.string)
    end

    it 'compiles XSL-FO through REXML' do
      fo = <<~XML
        <fo:root xmlns:fo="http://www.w3.org/1999/XSL/Format">
          <fo:layout-master-set>
            <fo:simple-page-master master-name="A4" page-width="210mm" page-height="297mm">
              <fo:region-body/>
            </fo:simple-page-master>
          </fo:layout-master-set>
          <fo:page-sequence master-reference="A4">
            <fo:flow flow-name="xsl-region-body">
              <fo:block font-family="Times-Roman" font-size="10pt">Hello world.</fo:block>
            </fo:flow>
          </fo:page-sequence>
        </fo:root>
      XML
      result = ractor_value(Ractor.new(fo) do |xml|
        compiled = Arrolio::Frontend::Fo::Compiler.new.compile(xml)
        [compiled.layout_spec.page_template(:A4).width.round(2), compiled.flowables.size]
      end)

      expect(result).to eq([595.28, 1])
    end

    it 'extracts MathML runs through Mml' do
      math = '<math xmlns="http://www.w3.org/1998/Math/MathML"><mi>x</mi><mo>+</mo><mn>1</mn></math>'
      expected = Arrolio::MathML::InlineRunExtractor.extract_from_xml(math).map(&:text)
      texts = ractor_value(Ractor.new(math) do |xml|
        Arrolio::MathML::InlineRunExtractor.extract_from_xml(xml).map(&:text)
      end)

      expect(expected).not_to be_empty
      expect(texts).to eq(expected)
    end

    it 'reads TTF metrics through Fontisan', :parallel do
      # Ruby 4.1 forbids the class_eval BinData::BasePrimitive#method_missing
      # performs on first use of a primitive accessor in a worker
      # (fontist/fontisan#485); re-enable once fontisan ships the fix.
      skip 'fontist/fontisan#485: Fontisan in a worker on Ruby 4.1' if RUBY_VERSION.start_with?('4.1')
      ttf = Dir.glob(File.expand_path('~/.fontist/fonts/{Arial,Times New Roman}*.ttf')).first
      skip 'no fontist-managed TTF installed' unless ttf

      result = ractor_value(Ractor.new(ttf) do |path|
        metrics = Arrolio::FontMetrics::TrueTypeMetrics.from_file('Probe', path)
        [metrics.units_per_em, metrics.advance_width('A').positive?]
      end)

      expect(result[0]).to be_positive
      expect(result[1]).to be(true)
    end

    it 'embeds a subset through Fontisan', :parallel do
      # Ruby 4.1 forbids the class_eval BinData::BasePrimitive#method_missing
      # performs on first use of a primitive accessor in a worker
      # (fontist/fontisan#485); re-enable once fontisan ships the fix.
      skip 'fontist/fontisan#485: Fontisan subsetting in a worker on Ruby 4.1' if RUBY_VERSION.start_with?('4.1')
      ttf = Dir.glob(File.expand_path('~/.fontist/fonts/{Arial,Times New Roman}*.ttf')).first
      skip 'no fontist-managed TTF installed' unless ttf

      ref = ractor_value(Ractor.new(ttf) do |path|
        embedder = Arrolio::Font::Embedder.new(Eikogram::Pdf::Document.new, path,
                                               base_font_name: 'Probe')
        embedder.embed([65]).class.name
      end)

      expect(ref).to eq('Eikogram::Pdf::Model::Reference')
    end

    it 'scans a font directory through Fontisan' do
      dir = File.expand_path('~/.fontist/fonts')
      skip 'no fontist-managed fonts installed' unless Dir.glob(File.join(dir, '*.ttf')).any?

      path = ractor_value(Ractor.new(dir) do |font_dir|
        scanner = Arrolio::FontScanner.new([font_dir])
        scanner.resolve(File.basename(Dir.glob(File.join(font_dir, '*.ttf')).first, '.*'))
      end)

      expect(path).to end_with('.ttf')
    end

    it 'publishes the system font index once and hands every Ractor the same shareable snapshot' do
      Arrolio::Global.reset!
      Arrolio::FontScanner.new.resolve('Arial') # the main Ractor scans once

      index = Arrolio::Global[:font_scanner_index]
      expect(index).to be_frozen
      expect(Ractor.shareable?(index)).to be(true)

      shared = ractor_value(Ractor.new do
        [Arrolio::FontScanner.new.index.equal?(Arrolio::Global[:font_scanner_index]),
         Arrolio::Global.key?(:font_scanner_index)]
      end)

      expect(shared).to eq([true, true])
    ensure
      Arrolio::Global.reset!
    end
  end

  describe 'main-Ractor-only APIs surface a contract error' do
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
