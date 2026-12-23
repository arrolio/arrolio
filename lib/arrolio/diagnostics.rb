# frozen_string_literal: true

require 'json'

module Arrolio
  # Reads the shared diagnostic code registry (schemas/diagnostic-codes.json).
  #
  # Ractor safety: the parsed registry is CONTEXT information — each Ractor's
  # Context owns a deep-frozen copy, so no Ractor ever mutates shared state.
  # The class-level API is a facade over Context.current.
  module Diagnostics
    # Frozen: a non-main Ractor may only read constants holding shareable
    # values.
    REGISTRY_PATH = File.expand_path('../../schemas/diagnostic-codes.json', __dir__).freeze

    class UnknownCode < Arrolio::Error; end

    # Per-Context registry: lazily loaded, deep-frozen, never shared.
    class Registry
      attr_reader :path

      def initialize(path: REGISTRY_PATH)
        @path = path
        @registry = nil
      end

      def registry
        @registry ||= load
      end

      def codes
        registry['codes']
      end

      def known?(code)
        codes.key?(code)
      end

      def fetch(code)
        codes.fetch(code) { raise UnknownCode, "unknown diagnostic code: #{code}" }
      end

      # Drops the memoized copy — used by specs.
      def reset!
        @registry = nil
      end

      private

      def load
        Ractor.make_shareable(JSON.parse(File.read(@path)))
      end
    end

    module_function

    def registry
      Context.current.diagnostics.registry
    end

    def codes
      Context.current.diagnostics.codes
    end

    def known?(code)
      Context.current.diagnostics.known?(code)
    end

    def fetch(code)
      Context.current.diagnostics.fetch(code)
    end

    # Drops the current Ractor's memoized registry — used by specs.
    def reset_registry!
      Context.current.diagnostics.reset!
    end
  end
end
