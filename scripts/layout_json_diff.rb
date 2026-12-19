#!/usr/bin/env ruby
# frozen_string_literal: true

# Golden layout.json diff harness (M0).
# Usage: bundle exec ruby scripts/layout_json_diff.rb EXPECTED ACTUAL

$LOAD_PATH.unshift(File.expand_path('../lib', __dir__))
require 'json'
require 'arrolio'

expected_path, actual_path = ARGV
if expected_path.nil? || actual_path.nil?
  warn 'usage: layout_json_diff.rb EXPECTED ACTUAL'
  exit 2
end

result = Arrolio::Harness::LayoutJsonDiff.diff(
  JSON.parse(File.read(expected_path)),
  JSON.parse(File.read(actual_path))
)

if result[:equal]
  puts 'layout.json: identical'
  exit 0
end

result[:differences].each { |difference| puts difference }
warn "layout.json: #{result[:differences].length} difference(s)"
exit 1
