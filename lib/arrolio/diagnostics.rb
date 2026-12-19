# frozen_string_literal: true

require 'json'

module Arrolio
  # Reads the one shared diagnostic code registry (schemas/diagnostic-codes.json).
  module Diagnostics
    REGISTRY_PATH = File.expand_path('../../schemas/diagnostic-codes.json', __dir__)

    class UnknownCode < Arrolio::Error; end

    module_function

    def registry
      @registry ||= JSON.parse(File.read(REGISTRY_PATH)).freeze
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

    def reset_registry!
      @registry = nil
    end
  end
end
