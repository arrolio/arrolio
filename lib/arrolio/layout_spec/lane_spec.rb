# frozen_string_literal: true

module Arrolio
  class LayoutSpec
    # An annotation placement track (09). Data only: adding an annotation
    # kind is a LayoutSpec entry, never an engine edit.
    LaneSpec = Struct.new(:lane, :size_ratio, :gap, :orientation, :collision,
                          :allow_break, keyword_init: true) do
      LANES = %i[over under inline_after margin marks interlinear marker
                 side-line annotation].freeze

      def initialize(*)
        super
        self.lane = lane&.to_sym
        self.orientation = orientation&.to_sym
        self.collision = collision&.to_sym
        freeze
      end
    end
  end
end
