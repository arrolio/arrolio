# frozen_string_literal: true

module Arrolio
  class LayoutSpec
    # A visibility layer for annotations (maps to a PDF OCG layer).
    Layer = Struct.new(:id, :name, :default, :conditions, keyword_init: true) do
      def initialize(*)
        super
        self.id = id&.to_s
        self.conditions = Array(conditions).freeze
        freeze
      end
    end
  end
end
