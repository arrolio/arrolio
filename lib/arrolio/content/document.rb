# frozen_string_literal: true


module Arrolio
  module Content
    # A parsed document. Deep-frozen and Ractor-shareable by construction:
    # the main Ractor parses XML once and hands the same Document to worker
    # Ractors, each of which lays it out on its own Context.
    class Document
      attr_reader :metadata, :sections, :preface, :bibliography, :cover,
                  :style_id, :footnotes, :title_block, :annotations,
                  :annotation_layers

      def self.build(metadata: {}, **opts, &block)
        Builder.build(metadata: metadata, **opts, &block)
      end

      def initialize(metadata: {}, sections: [], preface: [], bibliography: [],
                     cover: nil, style_id: :document, footnotes: [],
                     title_block: nil, annotations: [], annotation_layers: [])
        @metadata = metadata.to_h.freeze
        @sections = validate_sections(Array(sections), field: :sections).freeze
        @preface = validate_sections(Array(preface), field: :preface).freeze
        @bibliography = validate_sections(Array(bibliography), field: :bibliography).freeze
        @cover = cover
        @style_id = style_id.to_sym
        @footnotes = Array(footnotes).freeze
        @title_block = title_block
        @annotations = validate_annotations(Array(annotations)).freeze
        @annotation_layers = Array(annotation_layers).freeze
        Ractor.make_shareable(self)
      end

      def title = @metadata[:title] || @metadata['title']
      def docidentifier = @metadata[:docidentifier] || @metadata['docidentifier']
      def edition = @metadata[:edition] || @metadata['edition']

      def ==(other)
        other.is_a?(self.class) &&
          metadata == other.metadata && sections == other.sections &&
          preface == other.preface && bibliography == other.bibliography &&
          cover == other.cover && style_id == other.style_id &&
          footnotes == other.footnotes && annotations == other.annotations &&
          annotation_layers == other.annotation_layers
      end
      alias eql? ==

      def hash
        [self.class, metadata, sections, preface, bibliography, cover,
         style_id, footnotes, annotations, annotation_layers].hash
      end

      private

      def validate_annotations(array)
        array.each do |item|
          next if item.is_a?(Annotation)

          raise ::Arrolio::ContentError.new(
            "annotations must contain only Content::Annotation instances; got #{item.class}",
            node: item
          )
        end
        array
      end

      def validate_sections(array, field:)
        array.each do |item|
          next if item.is_a?(Section)

          raise ::Arrolio::ContentError.new(
            "#{field} must contain only Content::Section instances; got #{item.class}",
            node: item
          )
        end
        array
      end
    end
  end
end
