# frozen_string_literal: true

require 'set'

module Arrolio
  module Style
    # Immutable style registry. Every registered name is resolved at
    # construction time, so nothing mutates after +initialize+: the registry
    # is deep-frozen, Ractor-shareable GLOBAL READ-ONLY content, and a
    # LayoutSpec built around it can be shared across Ractors.
    class Registry
      attr_reader :overrides

      def initialize(overrides = {})
        @overrides = overrides.to_h { |name, attrs| [name.to_sym, attrs.transform_keys(&:to_sym)] }
        @resolved = @overrides.keys.to_h { |name| [name, resolve_chain(name)] }
        Ractor.make_shareable(@overrides)
        Ractor.make_shareable(@resolved)
        freeze
      end

      def resolve(name, fallback: Definition.new)
        @resolved.fetch(name.to_sym, fallback)
      end

      def names = @overrides.keys
      def key?(name) = @overrides.key?(name.to_sym)
      def [](name) = @overrides[name.to_sym]

      def ==(other)
        other.is_a?(self.class) && overrides == other.overrides
      end

      alias eql? ==

      def hash
        [self.class, overrides].hash
      end

      private

      # Walks the +parent+ chain (oldest first) and merges the attributes.
      def resolve_chain(name)
        chain = []
        cursor = name
        seen = Set.new
        while cursor && @overrides.key?(cursor) && seen.add?(cursor)
          chain << @overrides[cursor]
          parent = @overrides[cursor][:parent]
          cursor = parent&.to_sym
        end
        merged = chain.reverse_each.reduce({}) { |acc, attrs| acc.merge(attrs) }
        merged.delete(:parent)
        Definition.new(**merged)
      end
    end
  end
end
