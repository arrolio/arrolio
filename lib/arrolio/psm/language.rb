# frozen_string_literal: true

module Arrolio
  module Psm
    # Textual PSM language: parses to and prints from the typed
    # LayoutDocument. Lossless and canonical: parse(print(doc)) == doc and
    # printing a model always produces the same text.
    module Language
      autoload :Printer, 'arrolio/psm/language/printer'
      autoload :Reader, 'arrolio/psm/language/reader'

      ROOT_FIELDS = ['document', 'pages', 'streams', 'anchors', 'structure', 'annotations', 'diagnostics'].freeze

      DOCUMENT_INFO_FIELDS = ['id', 'title', 'lang', 'direction'].freeze
      PAGE_FIELDS = ['id', 'number', 'page_master', 'media_box', 'crop_box', 'bleed_box', 'rotation', 'regions',
                     'character_grid'].freeze
      REGION_FIELDS = ['name', 'rect', 'items'].freeze
      TEXT_BLOCK_FIELDS = ['id', 'role', 'rect', 'lines', 'style', 'character_grid'].freeze
      LINE_FIELDS = ['id', 'baseline', 'size', 'items', 'align'].freeze
      TEXT_RUN_FIELDS = ['id', 'font', 'size', 'text', 'glyphs', 'advances', 'offsets', 'direction', 'orientation',
                         'style', 'decorations'].freeze
      INLINE_BOX_FIELDS = ['id', 'rect', 'children', 'style'].freeze
      PATH_RUN_FIELDS = ['id', 'rect', 'path', 'style'].freeze
      IMAGE_RUN_FIELDS = ['id', 'rect', 'image'].freeze
      IMAGE_FIELDS = ['id', 'role', 'rect', 'image', 'style'].freeze
      PATH_FIELDS = ['id', 'role', 'rect', 'path', 'style'].freeze
      TABLE_FIELDS = ['id', 'role', 'rect', 'rows', 'style'].freeze
      GROUP_FIELDS = ['id', 'role', 'rect', 'children', 'style'].freeze
      ROW_FIELDS = ['id', 'cells'].freeze
      CELL_FIELDS = ['id', 'rect', 'items', 'colspan', 'rowspan'].freeze
      STREAM_FIELDS = ['id', 'flow', 'source', 'fragments'].freeze
      FRAGMENT_FIELDS = ['id', 'page', 'region', 'item_range', 'break'].freeze
      ANCHOR_FIELDS = ['id', 'source', 'page', 'box', 'glyph_range', 'kind'].freeze
      STRUCTURE_FIELDS = ['id', 'role', 'namespace', 'children', 'alt', 'actual_text', 'lang'].freeze
      BOX_REF_FIELDS = ['box'].freeze
      ANNOTATION_FIELDS = ['annotation', 'kind', 'layer', 'anchor', 'base_range', 'lane', 'rect', 'orientation',
                           'continuation'].freeze
      DIAGNOSTIC_FIELDS = ['code', 'severity', 'message', 'source'].freeze

      TAGGED_FORMS = {
        'text_block' => TEXT_BLOCK_FIELDS,
        'line' => LINE_FIELDS,
        'text_run' => TEXT_RUN_FIELDS,
        'inline_box' => INLINE_BOX_FIELDS,
        'path_run' => PATH_RUN_FIELDS,
        'image_run' => IMAGE_RUN_FIELDS,
        'image' => IMAGE_FIELDS,
        'path' => PATH_FIELDS,
        'table' => TABLE_FIELDS,
        'group' => GROUP_FIELDS
      }.freeze

      PLAIN_FORMS = {
        'page' => PAGE_FIELDS,
        'region' => REGION_FIELDS,
        'row' => ROW_FIELDS,
        'cell' => CELL_FIELDS,
        'stream' => STREAM_FIELDS,
        'fragment' => FRAGMENT_FIELDS,
        'anchor' => ANCHOR_FIELDS,
        'structure' => STRUCTURE_FIELDS,
        'box_ref' => BOX_REF_FIELDS,
        'annotation' => ANNOTATION_FIELDS,
        'diagnostic' => DIAGNOSTIC_FIELDS
      }.freeze

      ALIGNMENTS = ['left', 'right', 'center', 'justify', 'start', 'end', 'top', 'bottom'].freeze
      DIRECTIONS = ['ltr', 'rtl', 'ttb'].freeze
      ORIENTATIONS = ['upright', 'rotated'].freeze
      BREAK_KINDS = ['page', 'column', 'region', 'none'].freeze
      ANCHOR_KINDS = ['link', 'ref', 'annotation', 'structure'].freeze
      NAMESPACES = ['SSN_2_0', 'SSN_1_7', 'MATHML'].freeze
      SEVERITIES = ['error', 'warning', 'info'].freeze
      DECORATION_KINDS = ['underline', 'overline', 'side-line', 'emphasis-dot', 'wavy'].freeze
      DECORATION_SIDES = ['left', 'right', 'top', 'bottom', 'under', 'over', 'start', 'end'].freeze
      FLOW_PATTERN = /\A(body|footnote|float|annotation|running:[a-z][a-z0-9_-]*)\z/

      module_function

      # Parses PSM source text into a typed LayoutDocument. +context:+ pins
      # the Context whose artifact cache parses the grammar (default: the
      # current Ractor's Context).
      def parse(text, context: Context.current)
        document = ModelLanguage.parse_document(text, context: context)
        unless document.dialect == 'psm'
          raise LanguageError, "expected `psm` dialect, got `#{document.dialect}`"
        end

        fields = ModelLanguage::Contract.object_from_fields(
          document.fields, ROOT_FIELDS, method(:form_to_json)
        )
        root = { 'schema' => SCHEMA, 'schema_version' => document.version }
        ROOT_FIELDS.each do |key|
          root[key] = ModelLanguage::Contract.required_field(fields, key)
        end
        Reader.from_h(root)
      end

      # Prints a LayoutDocument in the canonical PSM language.
      def print(document)
        Printer.print(document)
      end

      # Builds a LayoutDocument from a JSON contract hash (the inverse of
      # Psm::Serializer.to_h).
      def from_h(hash)
        Reader.from_h(hash)
      end

      # Converts a parsed PSM form to its JSON contract hash.
      def form_to_json(form)
        converter = method(:form_to_json)
        if (allowed = TAGGED_FORMS[form.name])
          map = ModelLanguage::Contract.object_from_fields(form.fields, allowed, converter)
          map['type'] = form.name
          return map
        end
        if (allowed = PLAIN_FORMS[form.name])
          return ModelLanguage::Contract.object_from_fields(form.fields, allowed, converter)
        end

        raise LanguageError, "unknown PSM form `#{form.name}`"
      end
    end
  end
end
