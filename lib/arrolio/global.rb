# frozen_string_literal: true

module Arrolio
  # GLOBAL READ-ONLY content — the only state that may be shared across
  # Ractors.
  #
  # Every entry is deep-frozen through Ractor.make_shareable at registration
  # and the registry rebinds to a new frozen Hash, so each Ractor reads the
  # same immutable, shareable snapshot. Registration is a load-time,
  # MAIN-Ractor operation (Ruby rejects class-instance-variable writes from
  # non-main Ractors).
  #
  # Anything mutable, per-render, or lazily filled belongs on
  # Arrolio::Context, never here. Sharing is safe by construction: if a value
  # cannot be made shareable, registration raises instead of sharing it.
  module Global
    @entries = {}.freeze

    class << self
      attr_reader :entries

      # Registers +value+ as global read-only content. The value is
      # deep-frozen; registration returns it.
      def register(name, value)
        @entries = @entries.merge(name.to_sym => Ractor.make_shareable(value)).freeze
        value
      end

      def [](name)
        @entries[name.to_sym]
      end

      def key?(name)
        @entries.key?(name.to_sym)
      end

      def names
        @entries.keys
      end

      # Drops all entries — used by specs.
      def reset!
        @entries = {}.freeze
      end
    end
  end
end
