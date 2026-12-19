#!/usr/bin/env ruby
# frozen_string_literal: true

# Emits the OIML r060/1 layout.json (Paged Stream Model) and validates it
# against schemas/psm.schema.json.

$LOAD_PATH.unshift(File.expand_path('../lib', __dir__))
require 'arrolio'
require 'fileutils'
require_relative 'schema_validator'

FIXTURE = File.expand_path('~/src/mn/mn-samples-oiml/_site/documents/r060/1/document.presentation.xml')
SOURCE_DIR = File.expand_path('~/src/mn/mn-samples-oiml/sources/r060/1')
FLAVOR_DIR = File.expand_path('../flavors/oiml', __dir__)
OUTPUT = File.expand_path('../tmp/oiml.layout.json', __dir__)

unless File.exist?(FIXTURE)
  warn "OIML fixture not found: #{FIXTURE}"
  exit 0
end

FileUtils.mkdir_p(File.dirname(OUTPUT))
xml = File.read(FIXTURE)
document = Arrolio::ConfigDrivenPipeline.layout_psm(
  xml,
  flavor_dir: FLAVOR_DIR,
  input_path: FIXTURE,
  extra_image_dirs: [SOURCE_DIR]
)
hash = Arrolio::Psm::Serializer.to_h(document)
File.write(OUTPUT, Arrolio::Psm::Serializer.to_json(document))

errors = SchemaValidator.errors('psm', hash)
if errors.empty?
  boxed = document.pages.sum { |page| page.regions.sum { |region| region.items.length } }
  puts "layout.json: #{document.pages.length} pages, #{boxed} boxes -> #{OUTPUT}"
else
  warn "layout.json schema errors: #{errors.length}"
  errors.first(10).each { |error| warn "  #{error}" }
  exit 1
end
