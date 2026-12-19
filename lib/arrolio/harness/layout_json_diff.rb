# frozen_string_literal: true

require 'json'

module Arrolio
  module Harness
    # Diff two layout.json (PSM) documents and canonicalize JSON.
    # Pure stdlib; deterministic. The golden layout.json harness of M0.
    module LayoutJsonDiff
      Difference = Struct.new(:path, :kind, :expected, :actual, keyword_init: true) do
        def to_s
          "#{path} #{kind}: expected=#{expected.inspect} actual=#{actual.inspect}"
        end
      end

      module_function

      # Deterministic JSON: sorted object keys, fixed pretty formatting.
      def canonical_json(object)
        JSON.pretty_generate(sort_keys(object))
      end

      def sort_keys(object)
        case object
        when Hash
          object.keys.sort_by(&:to_s).to_h { |key| [key, sort_keys(object[key])] }
        when Array
          object.map { |value| sort_keys(value) }
        else
          object
        end
      end

      # Returns { equal: Boolean, differences: [Difference] }.
      def diff(expected, actual)
        differences = []
        compare(expected, actual, '', differences)
        { equal: differences.empty?, differences: differences }
      end

      def compare(expected, actual, path, differences)
        if expected.is_a?(Hash) && actual.is_a?(Hash)
          compare_hash(expected, actual, path, differences)
        elsif expected.is_a?(Array) && actual.is_a?(Array)
          compare_array(expected, actual, path, differences)
        elsif expected != actual
          differences << Difference.new(path: pointer(path), kind: 'changed',
                                        expected: expected, actual: actual)
        end
      end

      def compare_hash(expected, actual, path, differences)
        (expected.keys | actual.keys).sort_by(&:to_s).each do |key|
          child = "#{path}/#{key}"
          if !expected.key?(key)
            differences << Difference.new(path: pointer(child), kind: 'unexpected',
                                          expected: nil, actual: actual[key])
          elsif !actual.key?(key)
            differences << Difference.new(path: pointer(child), kind: 'missing',
                                          expected: expected[key], actual: nil)
          else
            compare(expected[key], actual[key], child, differences)
          end
        end
      end

      def compare_array(expected, actual, path, differences)
        (0...[expected.length, actual.length].max).each do |index|
          child = "#{path}/#{index}"
          if index >= actual.length
            differences << Difference.new(path: pointer(child), kind: 'missing',
                                          expected: expected[index], actual: nil)
          elsif index >= expected.length
            differences << Difference.new(path: pointer(child), kind: 'unexpected',
                                          expected: nil, actual: actual[index])
          else
            compare(expected[index], actual[index], child, differences)
          end
        end
      end

      def pointer(path)
        path.empty? ? '/' : path
      end
    end
  end
end
