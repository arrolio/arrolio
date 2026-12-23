# frozen_string_literal: true

require 'json'

module Arrolio
  # Reads the shared diagnostic code registry (schemas/diagnostic-codes.json).
  #
  # Ractor safety: the code registry is GLOBAL READ-ONLY content — loaded
  # once when this file loads on the main Ractor, deep-frozen, and shared
  # with every Ractor through Arrolio::Global. No per-Ractor copies exist.
  module Diagnostics
    # Frozen: a non-main Ractor may only read constants holding shareable
    # values.
    REGISTRY_PATH = File.expand_path('../../schemas/diagnostic-codes.json', __dir__).freeze

    class UnknownCode < Arrolio::Error; end

    Global.register(:diagnostic_codes, JSON.parse(File.read(REGISTRY_PATH)))

    module_function

    def registry
      Global[:diagnostic_codes]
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

    # Reloads the global registry from disk — used by specs.
    def reset_registry!
      Global.register(:diagnostic_codes, JSON.parse(File.read(REGISTRY_PATH)))
    end
  end
end
