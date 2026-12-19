# frozen_string_literal: true

module Arrolio
  module Frontend
    module Css
      # Output of one CSS compile pass: the compiled layout spec and the
      # loss-ledger diagnostics.
      Result = Struct.new(:layout_spec, :diagnostics, keyword_init: true) do
        def initialize(*)
          super
          self.diagnostics = Array(diagnostics).freeze
          freeze
        end
      end
    end
  end
end
