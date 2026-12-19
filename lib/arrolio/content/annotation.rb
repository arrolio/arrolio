# frozen_string_literal: true

module Arrolio
  module Content
    # An annotation over a content target (01/09): a CHAM or footnote-style
    # annotation carried by the Content model and later placed into PSM
    # lanes. Kinds come from the open registry (schemas/annotation-kinds.json);
    # unknown kinds round-trip unchanged.
    class Annotation
      attr_reader :id, :target, :kind, :params, :headword, :payload, :value,
                  :layer, :order, :display_order, :contributor

      def initialize(id:, target:, kind:, params: {}, headword: nil, payload: nil,
                     value: nil, layer: nil, order: nil, display_order: nil,
                     contributor: nil)
        @id = validate_id(id)
        @target = validate_target(target)
        @kind = validate_kind(kind)
        @params = (params || {}).to_h.freeze
        @headword = headword
        @payload = payload
        @value = value
        @layer = layer&.to_s
        @order = order
        @display_order = display_order
        @contributor = contributor&.to_s
        freeze
      end

      def ==(other)
        other.is_a?(self.class) &&
          id == other.id && target == other.target && kind == other.kind &&
          params == other.params && headword == other.headword &&
          payload == other.payload && value == other.value &&
          layer == other.layer && order == other.order &&
          display_order == other.display_order &&
          contributor == other.contributor
      end

      alias eql? ==

      def hash
        [self.class, id, target, kind, params, headword, payload, value,
         layer, order, display_order, contributor].hash
      end

      private

      def validate_id(id)
        value = id.to_s
        if value.empty?
          raise ::Arrolio::ContentError.new('Annotation id is required', node: id)
        end
        value
      end

      def validate_target(target)
        raise ::Arrolio::ContentError.new('Annotation target is required', node: target) unless target

        case target
        when String
          raise ::Arrolio::ContentError.new('Annotation target string is empty', node: target) if target.empty?
        when Hash
          raise ::Arrolio::ContentError.new('Annotation target hash is empty', node: target) if target.empty?
        else
          raise ::Arrolio::ContentError.new(
            "Annotation target must be a String or Hash; got #{target.class}", node: target
          )
        end
        target.frozen? ? target : target.dup.freeze
      end

      def validate_kind(kind)
        value = kind.to_s
        if value.empty?
          raise ::Arrolio::ContentError.new('Annotation kind is required', node: kind)
        end
        value
      end
    end
  end
end
