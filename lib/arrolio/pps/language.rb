# frozen_string_literal: true

module Arrolio
  module Pps
    # Textual PPS language: parses to and prints from the typed
    # PagePresentation. Lossless and canonical: parse(print(page)) == page.
    module Language
      autoload :Printer, 'arrolio/pps/language/printer'
      autoload :Reader, 'arrolio/pps/language/reader'

      ROOT_FIELDS = ['page', 'ops', 'resources'].freeze

      DRAW_SHAPE_FIELDS = ['shape', 'rect', 'style'].freeze
      DRAW_PATH_FIELDS = ['path', 'style'].freeze
      DRAW_IMAGE_FIELDS = ['image', 'rect'].freeze
      GLYPH_TEXT_FIELDS = ['font', 'glyphs', 'text', 'advances', 'offsets', 'direction', 'orientation', 'baseline',
                           'size', 'style'].freeze
      BEGIN_MARKED_CONTENT_FIELDS = ['tag', 'mcid', 'struct_id'].freeze
      END_MARKED_CONTENT_FIELDS = [].freeze
      BEGIN_ANNOTATION_FIELDS = ['kind', 'id', 'rect', 'struct_parent', 'target'].freeze
      END_ANNOTATION_FIELDS = ['id'].freeze

      SHAPE_KINDS = ['rect', 'ellipse', 'polygon', 'line'].freeze
      ANNOTATION_KINDS = ['link', 'field'].freeze
      IMAGE_FORMATS = ['png', 'jpeg', 'jpeg2000', 'svg'].freeze
      DIRECTIONS = ['ltr', 'rtl', 'ttb'].freeze
      ORIENTATIONS = ['upright', 'rotated'].freeze

      module_function

      # Parses PPS source text into a typed PagePresentation. +context:+
      # pins the Context whose artifact cache parses the grammar (default:
      # the current Ractor's Context).
      def parse(text, context: Context.current)
        document = ModelLanguage.parse_document(text, context: context)
        unless document.dialect == 'pps'
          raise LanguageError, "expected `pps` dialect, got `#{document.dialect}`"
        end

        root = { 'schema' => SCHEMA, 'schema_version' => document.version }
        parse_root_fields(document.fields, root)
        Reader.from_h(root)
      end

      # Prints a PagePresentation in the canonical PPS language.
      def print(presentation)
        Printer.print(presentation)
      end

      # Builds a PagePresentation from a JSON contract hash (the inverse of
      # Pps::Serializer.to_h).
      def from_h(hash)
        Reader.from_h(hash)
      end

      def parse_root_fields(fields, root)
        seen = {}
        fields.each do |key, value|
          raise LanguageError, "duplicate field `#{key}`" if seen[key]

          seen[key] = true
          case key
          when 'page'
            root['page'] = ModelLanguage::Contract.value_to_json(value, method(:form_to_json))
          when 'ops'
            root['ops'] = ops_to_json(value)
          when 'resources'
            root['resources'] = ModelLanguage::Contract.value_to_json(value, method(:form_to_json))
          else
            raise LanguageError, "unknown field `#{key}`"
          end
        end
        ROOT_FIELDS.each do |key|
          raise LanguageError, "missing required field `#{key}`" unless root.key?(key)
        end
      end

      def ops_to_json(value)
        unless value.is_a?(Array)
          raise LanguageError, '`ops` must be a list of op forms'
        end

        value.map do |item|
          case item
          when ModelLanguage::Form then form_to_json(item)
          when ModelLanguage::Word then empty_form_to_json(item.text)
          else raise LanguageError, 'ops must contain op forms'
          end
        end
      end

      def empty_form_to_json(word)
        case word
        when 'end_marked_content' then { 'op' => 'end_marked_content' }
        when 'end_annotation' then { 'op' => 'end_annotation' }
        else raise LanguageError, "unknown PPS op `#{word}`"
        end
      end

      # Converts a parsed PPS form to its JSON contract hash.
      def form_to_json(form)
        case form.name
        when 'draw_shape' then draw_form(form, 'shape', DRAW_SHAPE_FIELDS)
        when 'draw_path' then draw_form(form, 'path', DRAW_PATH_FIELDS)
        when 'draw_image' then draw_form(form, 'image', DRAW_IMAGE_FIELDS)
        when 'glyph_text' then glyph_form(form)
        when 'begin_marked_content'
          op_object('begin_marked_content',
                    fields_to_json(form.fields, BEGIN_MARKED_CONTENT_FIELDS))
        when 'end_marked_content'
          op_object('end_marked_content', fields_to_json(form.fields, END_MARKED_CONTENT_FIELDS))
        when 'begin_annotation'
          op_object('begin_annotation', fields_to_json(form.fields, BEGIN_ANNOTATION_FIELDS))
        when 'end_annotation'
          op_object('end_annotation', fields_to_json(form.fields, END_ANNOTATION_FIELDS))
        else
          raise LanguageError, "unknown PPS form `#{form.name}`"
        end
      end

      def fields_to_json(fields, allowed)
        ModelLanguage::Contract.object_from_fields(fields, allowed, method(:form_to_json))
      end

      def op_object(op, fields)
        { 'op' => op }.merge(fields)
      end

      def draw_form(form, kind, allowed)
        body = fields_to_json(form.fields, allowed)
        body['kind'] = kind
        { 'op' => 'draw', 'body' => body }
      end

      def glyph_form(form)
        run = fields_to_json(form.fields, GLYPH_TEXT_FIELDS)
        { 'op' => 'glyph_text', 'run' => run }
      end
    end
  end
end
