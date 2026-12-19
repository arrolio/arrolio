#!/usr/bin/env ruby
# frozen_string_literal: true

# Validate every schema fixture: valid-* must pass, invalid-* must fail.
# Usage: bundle exec ruby scripts/validate_schemas.rb

require_relative 'schema_validator'

failures = []
['content', 'layoutspec', 'psm', 'pps', 'diagnostics'].each do |model|
  Dir[SchemaValidator.fixture_path(model, 'valid-*.json')].each do |path|
    errors = SchemaValidator.errors(model, JSON.parse(File.read(path)))
    if errors.empty?
      puts "ok      #{path} (valid)"
    else
      failures << "#{path}: expected valid, got #{errors.length} error(s): #{errors.first(3).join('; ')}"
    end
  end
  Dir[SchemaValidator.fixture_path(model, 'invalid-*.json')].each do |path|
    if SchemaValidator.valid?(model, JSON.parse(File.read(path)))
      failures << "#{path}: expected invalid, but validated"
    else
      puts "ok      #{path} (rejected)"
    end
  end
end

if failures.empty?
  puts 'schema validation: all fixtures pass'
else
  warn failures.join("\n")
  exit 1
end
