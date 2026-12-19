# frozen_string_literal: true

require 'json'
require 'json_schemer'

# Development/test-only JSON Schema validation for the schemas/ directory.
# Nothing in lib/ requires this file, so the gem keeps no runtime schema dependency.
module SchemaValidator
  SCHEMA_DIR = File.expand_path('../schemas', __dir__)
  SCHEMA_URI_BASE = 'https://arrolio.org/schemas/'
  META_RESOLVER = JSONSchemer::Draft202012::Meta::SCHEMAS.to_proc

  module_function

  def schema_path(name)
    File.join(SCHEMA_DIR, "#{name}.schema.json")
  end

  def load_schema(name)
    JSON.parse(File.read(schema_path(name)))
  end

  def resolver
    proc do |uri|
      uri_s = uri.to_s
      if uri_s.start_with?(SCHEMA_URI_BASE)
        path = File.join(SCHEMA_DIR, File.basename(uri_s))
        raise JSONSchemer::UnknownRef, uri_s unless File.file?(path)

        JSON.parse(File.read(path))
      else
        META_RESOLVER.call(uri)
      end
    end
  end

  def validator(name)
    JSONSchemer.schema(load_schema(name), ref_resolver: resolver)
  end

  def errors(name, document)
    validator(name).validate(document).map { |e| e['error'] }.uniq
  end

  def valid?(name, document)
    errors(name, document).empty?
  end

  def fixture_path(model, file)
    File.join(SCHEMA_DIR, 'fixtures', model, file)
  end

  def registry(name)
    JSON.parse(File.read(File.join(SCHEMA_DIR, name)))
  end
end
