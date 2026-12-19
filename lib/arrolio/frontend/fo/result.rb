# frozen_string_literal: true

module Arrolio
  module Frontend
    module Fo
      # Output of one FO compile pass: the compiled layout spec, the
      # flowables in document order, and the loss-ledger diagnostics.
      Result = Struct.new(:layout_spec, :flowables, :diagnostics, keyword_init: true) do
        def initialize(*)
          super
          self.layout_spec = layout_spec
          self.flowables = Array(flowables).freeze
          self.diagnostics = Array(diagnostics).freeze
          freeze
        end
      end
    end
  end
end
