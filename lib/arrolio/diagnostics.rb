# frozen_string_literal: true

require 'json'

module Arrolio
  # Reads the shared diagnostic code registry (schemas/diagnostic-codes.json).
  #
  # Ractor safety: the code registry is GLOBAL READ-ONLY content declared as
  # a deep-frozen, shareable constant when this file loads. Every Ractor
  # reads the same constant; there is no load-time mutation of a global
  # registry and no per-Ractor copy.
  module Diagnostics
    # Frozen: a non-main Ractor may only read constants holding shareable
    # values.
    REGISTRY_PATH = File.expand_path('../../schemas/diagnostic-codes.json', __dir__).freeze

    class UnknownCode < Arrolio::Error; end

    REGISTRY = Ractor.make_shareable(JSON.parse(File.read(REGISTRY_PATH)))

    module_function

    def registry
      REGISTRY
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

    # Kept for API compatibility: the registry is a frozen declaration, so
    # there is no memoized copy to drop.
    def reset_registry!
      REGISTRY
    end
  end
end
