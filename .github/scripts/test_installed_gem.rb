#!/usr/bin/env ruby
# frozen_string_literal: true

# Verifies the INSTALLED arrolio gem (run after `gem install pkg/arrolio-*.gem`,
# not from the source tree). Exercises the native Rust extension through the
# Arrolio::Native surface with an in-memory sample flavor (no flavor
# artifacts ship in the gem), and falls back to reporting the pure-Ruby path
# when the extension is unavailable (e.g. the source gem or the x64-mingw32
# stub).

require 'json'
require 'rbconfig'

FIXTURES = File.expand_path('fixtures', __dir__)

def fail!(message)
  puts "  FAIL: #{message}"
  exit 1
end

def pass!(message)
  puts "  PASS: #{message}"
end

puts 'Test 1: Loading arrolio...'
begin
  require 'arrolio'
  pass!("arrolio loaded (version #{Arrolio::VERSION})")
rescue LoadError => e
  # A transitive pure-Ruby dependency may have no precompiled binary on some
  # platforms (a platform gem for every runtime is not guaranteed); the
  # native extension smoke only needs the gem's own loader. Gem activation
  # fails before adding the gem's lib dir, so add it explicitly.
  begin
    spec = Gem::Specification.find { |candidate| candidate.name == 'arrolio' }
    raise LoadError, 'arrolio gem specification not found' unless spec

    $LOAD_PATH.unshift(File.join(spec.full_gem_path, 'lib'))
    require 'arrolio/native'
    pass!("arrolio native loader loaded (full gem dependencies unavailable: #{e.message})")
  rescue LoadError => inner
    fail!("Could not load arrolio: #{e.message} (#{inner.message})")
  end
end

puts 'Test 2: Native extension...'
unless Arrolio::Native.available?
  fail!('Arrolio::Native is not available: the installed gem did not ship a loadable native extension')
end
version = Arrolio::Native.version
fail!('native version is empty') if version.to_s.empty?
pass!("Arrolio::Native #{version} loaded (#{RUBY_PLATFORM})")

puts 'Test 3: Engine artifacts through Arrolio::Native...'
xml = File.read(File.join(FIXTURES, 'sample.xml'))
flavor = Arrolio::Native::Flavor.load(FIXTURES, name: 'sample')

layout = Arrolio::Native.layout_json(xml, flavor)
fail!('layout.json lacks the arrolio.psm schema') unless layout.include?('"schema": "arrolio.psm"')
pass!("layout.json #{layout.bytesize} bytes (arrolio.psm)")

pps = Arrolio::Native.pps_json(xml, flavor)
fail!('pps.json lacks arrolio.pps') unless pps.include?('arrolio.pps')
pass!("pps.json #{pps.bytesize} bytes")

# A flavor directory path is accepted as well as an in-memory Flavor.
diagnostics = Arrolio::Native.diagnostics_json(xml, FIXTURES)
fail!('diagnostics.json lacks arrolio.diagnostics') unless diagnostics.include?('arrolio.diagnostics')
pass!("diagnostics.json #{diagnostics.bytesize} bytes (flavor directory)")

content = Arrolio::Native.content_json(xml, flavor)
fail!('content.json lacks arrolio.content') unless content.include?('arrolio.content')
pass!("content.json #{content.bytesize} bytes")

svg_pages = Arrolio::Native.render_svg_pages(xml, flavor)
fail!('render_svg_pages returned no pages') unless svg_pages.is_a?(Array) && !svg_pages.empty?
fail!('svg page lacks <svg>') unless svg_pages.first.include?('<svg')
pass!("svg pages: #{svg_pages.length}")

html = Arrolio::Native.render_html(xml, flavor)
fail!('render_html returned no HTML') unless html.include?('<html')
pass!("html #{html.bytesize} bytes")

epub = Arrolio::Native.render_epub(xml, flavor)
fail!('render_epub did not return a ZIP archive') unless epub.b.start_with?('PK')
pass!("epub #{epub.bytesize} bytes")

puts 'Test 4: PDF render through Arrolio::Native...'
metadata = Arrolio::Native::Metadata.new(title: 'Smoke', lang: 'en', author: 'Arrolio')
pdf = Arrolio::Native.render_pdf(xml, flavor, metadata: metadata)
fail!('render_pdf did not return a PDF header') unless pdf.b.start_with?('%PDF-')
pass!("pdf #{pdf.bytesize} bytes")

conformance_pdf = Arrolio::Native.render_pdf(xml, flavor, metadata: metadata, conformance: :pdfa4)
fail!('PDF/A-4 render lacks pdfaid') unless conformance_pdf.b.include?('pdfaid')
pass!("pdf/a-4 #{conformance_pdf.bytesize} bytes")

pipeline = Arrolio::Native::Pipeline.new(flavor, metadata: metadata, conformance: :pdfa4)
pipeline_layout = pipeline.layout_json(xml)
fail!('pipeline layout.json lacks arrolio.psm') unless pipeline_layout.include?('"schema": "arrolio.psm"')
pipeline_pdf = pipeline.render_pdf(xml)
fail!('pipeline render_pdf lacks the pdfaid marker') unless pipeline_pdf.b.include?('pdfaid')
pass!("pipeline layout #{pipeline_layout.bytesize} bytes, pdf #{pipeline_pdf.bytesize} bytes")

puts 'Test 5: Option validation and model-language helpers...'
begin
  Arrolio::Native.layout_json(xml, '/nonexistent/arrolio-flavor')
  fail!('layout_json succeeded on a missing flavor')
rescue RuntimeError => e
  fail!('error message missing') if e.message.empty?
  pass!("missing flavor error: #{e.message[0, 60]}")
end

begin
  Arrolio::Native.layout_json(xml, 42)
  fail!('layout_json accepted a non-flavor argument')
rescue ArgumentError
  pass!('invalid flavor argument rejected')
end

fail!('detect_dialect(psm) wrong') unless Arrolio::Native.detect_dialect("psm\n") == 'psm'
summary = Arrolio::Native.validate_json(
  JSON.generate(schema: 'arrolio.content', schema_version: '0.1.0', meta: {}, body: [])
)
fail!('validate_json summary wrong') unless summary.include?('"kind":"content"')
pass!('model-language helpers work')

puts ''
puts "All tests passed on #{RUBY_PLATFORM} (ruby #{RUBY_VERSION})!"
exit 0
