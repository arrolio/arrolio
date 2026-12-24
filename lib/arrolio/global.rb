# frozen_string_literal: true

module Arrolio
  # GLOBAL READ-ONLY content — the only state that may be shared across
  # Ractors.
  #
  # Every entry is deep-frozen through Ractor.make_shareable at registration
  # and the registry rebinds to a new frozen Hash, so each Ractor reads the
  # same immutable, shareable snapshot. Registration is a MAIN-Ractor
  # operation — Ruby rejects class-instance-variable writes from non-main
  # Ractors, and a non-main Ractor gets a RactorContractError instead of
  # that isolation error.
  #
  # Lazy loading: +load+ builds and registers an entry the first time the
  # main Ractor asks for it; workers then read the frozen snapshot. A worker
  # that asks for an entry the main Ractor never loaded gets a
  # RactorContractError (it cannot publish a value).
  #
  # Anything mutable, per-render, or lazily filled per Ractor belongs on
  # Arrolio::Context, never here. Sharing is safe by construction: if a value
  # cannot be made shareable, registration raises instead of sharing it.
  module Global
    @entries = {}.freeze

    class << self
      attr_reader :entries

      # Registers +value+ as global read-only content. The value is
      # deep-frozen; registration returns it.
      def register(name, value)
        Context.require_main_ractor!(
          'Arrolio::Global.register',
          reason: 'global read-only content is registered on the main Ractor, at load time'
        )
        @entries = @entries.merge(name.to_sym => Ractor.make_shareable(value)).freeze
        value
      end

      # Returns the entry registered under +name+, building and registering
      # it with the block first when it is missing (main Ractor only).
      def load(name)
        key = name.to_sym
        return @entries[key] if @entries.key?(key)

        register(key, yield)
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
        Context.require_main_ractor!(
          'Arrolio::Global.reset!',
          reason: 'global read-only content is managed on the main Ractor'
        )
        @entries = {}.freeze
      end
    end
  end
end
