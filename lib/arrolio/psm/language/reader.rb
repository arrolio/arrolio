# frozen_string_literal: true

module Arrolio
  module Psm
    module Language
      # Builds a typed PSM model from the JSON contract hash (the inverse of
      # Psm::Serializer.to_h).
      module Reader
        ROOT_KEYS = ['schema', 'schema_version', 'document', 'pages', 'streams', 'anchors', 'structure', 'annotations',
                     'diagnostics'].freeze

        module_function

        def from_h(hash)
          model = ModelLanguage::Contract
          hash = model.expect_hash(hash, 'psm')
          model.expect_fields(hash, ROOT_KEYS, 'psm')
          validate_identity(hash)
          LayoutDocument.new(
            document: document_info(model.required(hash, 'document', 'psm'), 'document'),
            pages: list(model.required(hash, 'pages', 'psm'), 'pages') { |item, path| page(item, path) },
            streams: list(model.required(hash, 'streams', 'psm'), 'streams') do |item, path|
              stream(item, path)
            end,
            anchors: list(model.required(hash, 'anchors', 'psm'), 'anchors') do |item, path|
              anchor(item, path)
            end,
            structure: struct_node(model.required(hash, 'structure', 'psm'), 'structure'),
            annotations: list(model.required(hash, 'annotations', 'psm'), 'annotations') do |item, path|
              annotation(item, path)
            end,
            diagnostics: list(model.required(hash, 'diagnostics', 'psm'), 'diagnostics') do |item, path|
              diagnostic(item, path)
            end
          )
        end

        def validate_identity(hash)
          if hash.key?('schema') && hash['schema'] != SCHEMA
            raise LanguageError, "invalid PSM schema `#{hash['schema']}`"
          end
          return unless hash.key?('schema_version')
          return if hash['schema_version'] == SCHEMA_VERSION

          raise LanguageError,
                "unsupported PSM schema version `#{hash['schema_version']}` " \
                "(expected `#{SCHEMA_VERSION}`)"
        end

        def list(value, path)
          items = ModelLanguage::Contract.expect_array(value, path)
          items.each_with_index.map { |item, index| yield(item, "#{path}[#{index}]") }
        end

        def document_info(value, path)
          model = ModelLanguage::Contract
          hash = model.expect_hash(value, path)
          model.expect_fields(hash, DOCUMENT_INFO_FIELDS, path)
          DocumentInfo.new(
            id: model.optional_string(hash, 'id', path),
            title: model.expect_string(model.required(hash, 'title', path), "#{path}.title"),
            lang: model.expect_string(model.required(hash, 'lang', path), "#{path}.lang"),
            direction: model.expect_enum(model.required(hash, 'direction', path), ['ltr', 'rtl'],
                                         "#{path}.direction")
          )
        end

        def page(value, path)
          model = ModelLanguage::Contract
          hash = model.expect_hash(value, path)
          model.expect_fields(hash, PAGE_FIELDS, path)
          Page.new(
            id: model.optional_string(hash, 'id', path),
            number: model.expect_integer(model.required(hash, 'number', path), "#{path}.number"),
            page_master: model.expect_string(model.required(hash, 'page_master', path),
                                             "#{path}.page_master"),
            media_box: model.read_rect(model.required(hash, 'media_box', path), "#{path}.media_box"),
            crop_box: read_optional_rect(hash, 'crop_box', path),
            bleed_box: read_optional_rect(hash, 'bleed_box', path),
            rotation: model.optional_integer(hash, 'rotation', path),
            regions: list(model.required(hash, 'regions', path), "#{path}.regions") do |item, p|
              region(item, p)
            end,
            character_grid: read_optional_grid(hash, 'character_grid', path)
          )
        end

        def read_optional_rect(hash, key, path)
          value = hash[key]
          value.nil? ? nil : ModelLanguage::Contract.read_rect(value, "#{path}.#{key}")
        end

        def read_optional_grid(hash, key, path)
          value = hash[key]
          value.nil? ? nil : ModelLanguage::Contract.read_character_grid(value, "#{path}.#{key}")
        end

        def region(value, path)
          model = ModelLanguage::Contract
          hash = model.expect_hash(value, path)
          model.expect_fields(hash, REGION_FIELDS, path)
          Region.new(
            name: model.expect_string(model.required(hash, 'name', path), "#{path}.name"),
            rect: model.read_rect(model.required(hash, 'rect', path), "#{path}.rect"),
            items: list(model.required(hash, 'items', path), "#{path}.items") do |item, p|
              box(item, p)
            end
          )
        end

        def box(value, path)
          model = ModelLanguage::Contract
          hash = model.expect_hash(value, path)
          type = model.expect_string(model.required(hash, 'type', path), "#{path}.type")
          case type
          when 'text_block' then text_block(hash, path)
          when 'image' then image(hash, path)
          when 'path' then path_node(hash, path)
          when 'group' then group(hash, path)
          when 'line', 'text_run', 'inline_box', 'path_run', 'image_run', 'table'
            raise LanguageError,
                  "#{path}: PSM box `#{type}` is not supported by the Ruby PSM model"
          else
            raise LanguageError, "#{path}: unknown PSM box type `#{type}`"
          end
        end

        def text_block(hash, path)
          model = ModelLanguage::Contract
          model.expect_fields(hash, ['type'] + TEXT_BLOCK_FIELDS, path)
          TextBlock.new(
            id: model.expect_string(model.required(hash, 'id', path), "#{path}.id"),
            role: model.optional_string(hash, 'role', path),
            rect: model.read_rect(model.required(hash, 'rect', path), "#{path}.rect"),
            lines: list(model.required(hash, 'lines', path), "#{path}.lines") do |item, p|
              line(item, p)
            end,
            style: model.read_style(hash['style'], "#{path}.style"),
            character_grid: read_optional_grid(hash, 'character_grid', path)
          )
        end

        def line(value, path)
          model = ModelLanguage::Contract
          hash = model.expect_hash(value, path)
          model.expect_fields(hash, ['type'] + LINE_FIELDS, path)
          type = model.expect_string(model.required(hash, 'type', path), "#{path}.type")
          raise LanguageError, "#{path}: expected `line` form, got `#{type}`" unless type == 'line'

          Line.new(
            id: model.expect_string(model.required(hash, 'id', path), "#{path}.id"),
            baseline: model.read_point(model.required(hash, 'baseline', path), "#{path}.baseline"),
            extent: model.read_size(model.required(hash, 'size', path), "#{path}.size"),
            items: list(model.required(hash, 'items', path), "#{path}.items") do |item, p|
              run(item, p)
            end,
            align: model.optional_enum(hash, 'align', ALIGNMENTS, path)
          )
        end

        def run(value, path)
          model = ModelLanguage::Contract
          hash = model.expect_hash(value, path)
          type = model.expect_string(model.required(hash, 'type', path), "#{path}.type")
          case type
          when 'text_run' then text_run(hash, path)
          when 'inline_box', 'path_run', 'image_run'
            raise LanguageError,
                  "#{path}: PSM run `#{type}` is not supported by the Ruby PSM model"
          else
            raise LanguageError, "#{path}: unknown PSM run type `#{type}`"
          end
        end

        def text_run(hash, path)
          model = ModelLanguage::Contract
          model.expect_fields(hash, ['type'] + TEXT_RUN_FIELDS, path)
          TextRun.new(
            id: model.expect_string(model.required(hash, 'id', path), "#{path}.id"),
            font: model.expect_string(model.required(hash, 'font', path), "#{path}.font"),
            font_size: model.expect_number(model.required(hash, 'size', path), "#{path}.size"),
            text: model.optional_string(hash, 'text', path),
            glyphs: read_integer_list(hash, 'glyphs', path),
            advances: read_number_list(hash, 'advances', path),
            offsets: read_point_list(hash, 'offsets', path),
            direction: model.expect_enum(model.required(hash, 'direction', path), DIRECTIONS,
                                         "#{path}.direction"),
            orientation: model.expect_enum(model.required(hash, 'orientation', path),
                                           ORIENTATIONS, "#{path}.orientation"),
            style: model.read_style(hash['style'], "#{path}.style"),
            decorations: read_decorations(hash, path)
          )
        end

        def read_integer_list(hash, key, path)
          value = hash[key]
          return nil if value.nil?

          list(value, "#{path}.#{key}") do |item, p|
            ModelLanguage::Contract.expect_integer(item, p)
          end
        end

        def read_number_list(hash, key, path)
          value = hash[key]
          return nil if value.nil?

          list(value, "#{path}.#{key}") do |item, p|
            ModelLanguage::Contract.expect_number(item, p)
          end
        end

        def read_point_list(hash, key, path)
          value = hash[key]
          return nil if value.nil?

          list(value, "#{path}.#{key}") do |item, p|
            ModelLanguage::Contract.read_point(item, p)
          end
        end

        def read_decorations(hash, path)
          value = hash['decorations']
          return nil if value.nil?

          list(value, "#{path}.decorations") { |item, p| decoration(item, p) }
        end

        def decoration(value, path)
          model = ModelLanguage::Contract
          hash = model.expect_hash(value, path)
          model.expect_fields(hash, ['kind', 'side', 'style'], path)
          RunDecoration.new(
            kind: model.expect_enum(model.required(hash, 'kind', path), DECORATION_KINDS,
                                    "#{path}.kind"),
            side: model.optional_enum(hash, 'side', DECORATION_SIDES, path),
            style: model.read_style(hash['style'], "#{path}.style")
          )
        end

        def image(hash, path)
          model = ModelLanguage::Contract
          model.expect_fields(hash, ['type'] + IMAGE_FIELDS, path)
          Image.new(
            id: model.expect_string(model.required(hash, 'id', path), "#{path}.id"),
            role: model.optional_string(hash, 'role', path),
            rect: model.read_rect(model.required(hash, 'rect', path), "#{path}.rect"),
            image: model.read_image_ref(model.required(hash, 'image', path), "#{path}.image"),
            style: model.read_style(hash['style'], "#{path}.style")
          )
        end

        def path_node(hash, path)
          model = ModelLanguage::Contract
          model.expect_fields(hash, ['type'] + PATH_FIELDS, path)
          rect = hash['rect']
          Path.new(
            id: model.expect_string(model.required(hash, 'id', path), "#{path}.id"),
            role: model.optional_string(hash, 'role', path),
            rect: rect.nil? ? nil : model.read_rect(rect, "#{path}.rect"),
            path: model.read_path_commands(model.required(hash, 'path', path), "#{path}.path"),
            style: model.read_style(hash['style'], "#{path}.style")
          )
        end

        def group(hash, path)
          model = ModelLanguage::Contract
          model.expect_fields(hash, ['type'] + GROUP_FIELDS, path)
          Group.new(
            id: model.expect_string(model.required(hash, 'id', path), "#{path}.id"),
            role: model.optional_string(hash, 'role', path),
            rect: model.read_rect(model.required(hash, 'rect', path), "#{path}.rect"),
            children: list(model.required(hash, 'children', path), "#{path}.children") do |item, p|
              box(item, p)
            end,
            style: model.read_style(hash['style'], "#{path}.style")
          )
        end

        def stream(value, path)
          model = ModelLanguage::Contract
          hash = model.expect_hash(value, path)
          model.expect_fields(hash, STREAM_FIELDS, path)
          flow = model.expect_string(model.required(hash, 'flow', path), "#{path}.flow")
          raise LanguageError, "#{path}.flow: invalid flow `#{flow}`" unless FLOW_PATTERN.match?(flow)

          Stream.new(
            id: model.expect_string(model.required(hash, 'id', path), "#{path}.id"),
            flow: flow,
            source: read_content_ref(hash['source'], "#{path}.source"),
            fragments: list(model.required(hash, 'fragments', path), "#{path}.fragments") do |item, p|
              fragment(item, p)
            end
          )
        end

        def read_content_ref(value, path)
          model = ModelLanguage::Contract
          return nil if value.nil?
          return model.expect_string(value, path) if value.is_a?(String)

          hash = model.expect_hash(value, path)
          model.expect_fields(hash, ['node', 'offset_range'], path)
          out = {}
          node = hash['node']
          out['node'] = model.expect_string(node, "#{path}.node") unless node.nil?
          range = hash['offset_range']
          out['offset_range'] = model.read_range(range, "#{path}.offset_range") unless range.nil?
          out
        end

        def fragment(value, path)
          model = ModelLanguage::Contract
          hash = model.expect_hash(value, path)
          model.expect_fields(hash, FRAGMENT_FIELDS, path)
          Fragment.new(
            id: model.optional_string(hash, 'id', path),
            page: model.expect_integer(model.required(hash, 'page', path), "#{path}.page"),
            region: model.expect_string(model.required(hash, 'region', path), "#{path}.region"),
            item_range: model.read_range(model.required(hash, 'item_range', path),
                                         "#{path}.item_range"),
            break_kind: model.expect_enum(model.required(hash, 'break', path), BREAK_KINDS,
                                          "#{path}.break")
          )
        end

        def anchor(value, path)
          model = ModelLanguage::Contract
          hash = model.expect_hash(value, path)
          model.expect_fields(hash, ANCHOR_FIELDS, path)
          source = model.expect_hash(model.required(hash, 'source', path), "#{path}.source")
          Anchor.new(
            id: model.optional_string(hash, 'id', path),
            source: anchor_source(source, "#{path}.source"),
            page: model.expect_integer(model.required(hash, 'page', path), "#{path}.page"),
            box_id: model.expect_string(model.required(hash, 'box', path), "#{path}.box"),
            glyph_range: read_optional_range(hash, 'glyph_range', path),
            kind: model.expect_enum(model.required(hash, 'kind', path), ANCHOR_KINDS,
                                    "#{path}.kind")
          )
        end

        def anchor_source(hash, path)
          model = ModelLanguage::Contract
          model.expect_fields(hash, ['node', 'offset_range'], path)
          AnchorSource.new(
            node: model.expect_string(model.required(hash, 'node', path), "#{path}.node"),
            offset_range: model.read_range(model.required(hash, 'offset_range', path),
                                           "#{path}.offset_range")
          )
        end

        def read_optional_range(hash, key, path)
          value = hash[key]
          value.nil? ? nil : ModelLanguage::Contract.read_range(value, "#{path}.#{key}")
        end

        def struct_node(value, path)
          model = ModelLanguage::Contract
          hash = model.expect_hash(value, path)
          model.expect_fields(hash, STRUCTURE_FIELDS, path)
          StructNode.new(
            id: model.expect_string(model.required(hash, 'id', path), "#{path}.id"),
            role: model.expect_string(model.required(hash, 'role', path), "#{path}.role"),
            namespace: model.expect_enum(model.required(hash, 'namespace', path), NAMESPACES,
                                         "#{path}.namespace"),
            children: list(model.required(hash, 'children', path), "#{path}.children") do |child, p|
              struct_child(child, p)
            end,
            alt: model.optional_string(hash, 'alt', path),
            actual_text: model.optional_string(hash, 'actual_text', path),
            lang: model.optional_string(hash, 'lang', path)
          )
        end

        def struct_child(value, path)
          model = ModelLanguage::Contract
          hash = model.expect_hash(value, path)
          if hash.key?('box')
            model.expect_fields(hash, BOX_REF_FIELDS, path)
            return BoxRef.new(
              box_id: model.expect_string(model.required(hash, 'box', path), "#{path}.box")
            )
          end
          struct_node(hash, path)
        end

        def annotation(value, path)
          model = ModelLanguage::Contract
          hash = model.expect_hash(value, path)
          model.expect_fields(hash, ANNOTATION_FIELDS, path)
          PlacedAnnotation.new(
            annotation: model.expect_string(model.required(hash, 'annotation', path),
                                            "#{path}.annotation"),
            kind: model.expect_string(model.required(hash, 'kind', path), "#{path}.kind"),
            layer: model.optional_string(hash, 'layer', path),
            anchor: model.expect_string(model.required(hash, 'anchor', path), "#{path}.anchor"),
            base_range: read_optional_range(hash, 'base_range', path),
            lane: model.expect_string(model.required(hash, 'lane', path), "#{path}.lane"),
            rect: model.read_rect(model.required(hash, 'rect', path), "#{path}.rect"),
            orientation: model.optional_enum(hash, 'orientation', ORIENTATIONS, path),
            continuation: model.optional_boolean(hash, 'continuation', path)
          )
        end

        def diagnostic(value, path)
          model = ModelLanguage::Contract
          hash = model.expect_hash(value, path)
          model.expect_fields(hash, DIAGNOSTIC_FIELDS, path)
          Diagnostic.new(
            code: model.expect_string(model.required(hash, 'code', path), "#{path}.code"),
            severity: model.expect_enum(model.required(hash, 'severity', path), SEVERITIES,
                                        "#{path}.severity"),
            message: model.expect_string(model.required(hash, 'message', path), "#{path}.message"),
            source: read_diagnostic_source(hash['source'], "#{path}.source")
          )
        end

        def read_diagnostic_source(value, path)
          model = ModelLanguage::Contract
          return nil if value.nil?
          return model.expect_string(value, path) if value.is_a?(String)

          model.normalize_json(model.expect_hash(value, path))
        end
      end
    end
  end
end
