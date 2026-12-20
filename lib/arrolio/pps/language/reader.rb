# frozen_string_literal: true

module Arrolio
  module Pps
    module Language
      # Builds a typed PPS model from the JSON contract hash (the inverse of
      # Pps::Serializer.to_h).
      module Reader
        ROOT_KEYS = ['schema', 'schema_version', 'page', 'ops', 'resources'].freeze
        GLYPH_RUN_FIELDS = ['font', 'id', 'anchors', 'glyphs', 'text', 'advances', 'offsets',
                            'direction', 'orientation', 'baseline', 'size', 'style'].freeze

        module_function

        def from_h(hash)
          model = ModelLanguage::Contract
          hash = model.expect_hash(hash, 'pps')
          model.expect_fields(hash, ROOT_KEYS, 'pps')
          validate_identity(hash)
          PagePresentation.new(
            page: page_ref(model.required(hash, 'page', 'pps'), 'page'),
            ops: list(model.required(hash, 'ops', 'pps'), 'ops') { |item, path| op(item, path) },
            resources: resources(model.required(hash, 'resources', 'pps'), 'resources')
          )
        end

        def validate_identity(hash)
          if hash.key?('schema') && hash['schema'] != SCHEMA
            raise LanguageError, "invalid PPS schema `#{hash['schema']}`"
          end
          return unless hash.key?('schema_version')
          return if hash['schema_version'] == SCHEMA_VERSION

          raise LanguageError,
                "unsupported PPS schema version `#{hash['schema_version']}` " \
                "(expected `#{SCHEMA_VERSION}`)"
        end

        def list(value, path)
          items = ModelLanguage::Contract.expect_array(value, path)
          items.each_with_index.map { |item, index| yield(item, "#{path}[#{index}]") }
        end

        def page_ref(value, path)
          model = ModelLanguage::Contract
          hash = model.expect_hash(value, path)
          model.expect_fields(hash, ['number', 'page_master'], path)
          PageRef.new(
            number: model.expect_integer(model.required(hash, 'number', path), "#{path}.number"),
            page_master: model.optional_string(hash, 'page_master', path)
          )
        end

        def op(value, path)
          model = ModelLanguage::Contract
          hash = model.expect_hash(value, path)
          op_name = model.expect_string(model.required(hash, 'op', path), "#{path}.op")
          case op_name
          when 'draw' then draw_op(hash, path)
          when 'glyph_text' then glyph_text_op(hash, path)
          when 'begin_marked_content' then begin_marked_content_op(hash, path)
          when 'end_marked_content' then end_marked_content_op(hash, path)
          when 'begin_annotation' then begin_annotation_op(hash, path)
          when 'end_annotation' then end_annotation_op(hash, path)
          else raise LanguageError, "#{path}: unknown PPS op `#{op_name}`"
          end
        end

        def draw_op(hash, path)
          model = ModelLanguage::Contract
          model.expect_fields(hash, ['op', 'body'], path)
          body_path = "#{path}.body"
          body = model.expect_hash(model.required(hash, 'body', path), body_path)
          kind = model.expect_string(model.required(body, 'kind', body_path), "#{body_path}.kind")
          case kind
          when 'shape' then DrawOp.new(body: shape_draw(body, body_path))
          when 'path' then DrawOp.new(body: path_draw(body, body_path))
          when 'image' then DrawOp.new(body: image_draw(body, body_path))
          else raise LanguageError, "#{body_path}: unknown PPS draw kind `#{kind}`"
          end
        end

        def shape_draw(hash, path)
          model = ModelLanguage::Contract
          model.expect_fields(hash, ['kind', 'shape', 'rect', 'style'], path)
          ShapeDraw.new(
            shape: model.expect_enum(model.required(hash, 'shape', path), SHAPE_KINDS,
                                     "#{path}.shape"),
            rect: model.read_rect(model.required(hash, 'rect', path), "#{path}.rect"),
            style: model.read_style(hash['style'], "#{path}.style")
          )
        end

        def path_draw(hash, path)
          model = ModelLanguage::Contract
          model.expect_fields(hash, ['kind', 'path', 'style'], path)
          PathDraw.new(
            path: model.read_path_commands(model.required(hash, 'path', path), "#{path}.path"),
            style: model.read_style(hash['style'], "#{path}.style")
          )
        end

        def image_draw(hash, path)
          model = ModelLanguage::Contract
          model.expect_fields(hash, ['kind', 'image', 'rect'], path)
          ImageDraw.new(
            image: model.expect_string(model.required(hash, 'image', path), "#{path}.image"),
            rect: model.read_rect(model.required(hash, 'rect', path), "#{path}.rect")
          )
        end

        def glyph_text_op(hash, path)
          model = ModelLanguage::Contract
          model.expect_fields(hash, ['op', 'run'], path)
          run_path = "#{path}.run"
          run = model.expect_hash(model.required(hash, 'run', path), run_path)
          GlyphTextOp.new(run: glyph_run(run, run_path))
        end

        def glyph_run(hash, path)
          model = ModelLanguage::Contract
          model.expect_fields(hash, GLYPH_RUN_FIELDS, path)
          GlyphRun.new(
            font: model.expect_string(model.required(hash, 'font', path), "#{path}.font"),
            id: model.optional_string(hash, 'id', path),
            anchors: read_string_list(hash, 'anchors', path),
            glyphs: read_integer_list(hash, 'glyphs', path),
            text: model.optional_string(hash, 'text', path),
            advances: read_advances(hash, path),
            offsets: read_point_list(hash, 'offsets', path),
            direction: model.expect_enum(model.required(hash, 'direction', path), DIRECTIONS,
                                         "#{path}.direction"),
            orientation: model.expect_enum(model.required(hash, 'orientation', path),
                                           ORIENTATIONS, "#{path}.orientation"),
            baseline: model.read_point(model.required(hash, 'baseline', path), "#{path}.baseline"),
            font_size: model.optional_number(hash, 'size', path),
            style: model.read_style(hash['style'], "#{path}.style")
          )
        end

        def read_advances(hash, path)
          value = hash['advances']
          unless value.is_a?(Array)
            raise LanguageError, "#{path}.advances: expected a list, got #{value.inspect}"
          end

          list(value, "#{path}.advances") do |item, p|
            ModelLanguage::Contract.expect_number(item, p)
          end
        end

        def read_string_list(hash, key, path)
          value = hash[key]
          return nil if value.nil?

          list(value, "#{path}.#{key}") do |item, p|
            ModelLanguage::Contract.expect_string(item, p)
          end
        end

        def read_integer_list(hash, key, path)
          value = hash[key]
          return nil if value.nil?

          list(value, "#{path}.#{key}") do |item, p|
            ModelLanguage::Contract.expect_integer(item, p)
          end
        end

        def read_point_list(hash, key, path)
          value = hash[key]
          return nil if value.nil?

          list(value, "#{path}.#{key}") do |item, p|
            ModelLanguage::Contract.read_point(item, p)
          end
        end

        def begin_marked_content_op(hash, path)
          model = ModelLanguage::Contract
          model.expect_fields(hash, ['op', 'tag', 'mcid', 'struct_id'], path)
          BeginMarkedContentOp.new(
            tag: model.expect_string(model.required(hash, 'tag', path), "#{path}.tag"),
            mcid: model.expect_integer(model.required(hash, 'mcid', path), "#{path}.mcid"),
            struct_id: model.expect_string(model.required(hash, 'struct_id', path),
                                           "#{path}.struct_id")
          )
        end

        def end_marked_content_op(hash, path)
          model = ModelLanguage::Contract
          model.expect_fields(hash, ['op'], path)
          EndMarkedContentOp.new
        end

        def begin_annotation_op(hash, path)
          model = ModelLanguage::Contract
          model.expect_fields(hash, ['op', 'kind', 'id', 'rect', 'struct_parent', 'target'], path)
          BeginAnnotationOp.new(
            kind: model.expect_enum(model.required(hash, 'kind', path), ANNOTATION_KINDS,
                                    "#{path}.kind"),
            annotation_id: model.optional_string(hash, 'id', path),
            rect: read_optional_rect(hash, 'rect', path),
            struct_parent: model.optional_integer(hash, 'struct_parent', path),
            target: read_target(hash['target'], "#{path}.target")
          )
        end

        def end_annotation_op(hash, path)
          model = ModelLanguage::Contract
          model.expect_fields(hash, ['op', 'id'], path)
          EndAnnotationOp.new(annotation_id: model.optional_string(hash, 'id', path))
        end

        def read_optional_rect(hash, key, path)
          value = hash[key]
          value.nil? ? nil : ModelLanguage::Contract.read_rect(value, "#{path}.#{key}")
        end

        def read_target(value, path)
          model = ModelLanguage::Contract
          return nil if value.nil?
          return model.expect_string(value, path) if value.is_a?(String)

          model.normalize_json(model.expect_hash(value, path))
        end

        def resources(value, path)
          model = ModelLanguage::Contract
          hash = model.expect_hash(value, path)
          model.expect_fields(hash, ['fonts', 'images', 'colours'], path)
          Resources.new(
            fonts: read_fonts(hash['fonts'], "#{path}.fonts"),
            images: read_images(hash['images'], "#{path}.images"),
            colours: read_colours(hash['colours'], "#{path}.colours")
          )
        end

        def read_fonts(value, path)
          model = ModelLanguage::Contract
          return nil if value.nil?

          hash = model.expect_hash(value, path)
          hash.each_with_object({}) do |(key, item), out|
            out[key_string(key, path)] = font_resource(item, "#{path}.#{key}")
          end
        end

        def font_resource(value, path)
          model = ModelLanguage::Contract
          hash = model.expect_hash(value, path)
          model.expect_fields(hash, ['name', 'program', 'cid', 'widths', 'to_unicode', 'subset', 'embedded'], path)
          FontResource.new(
            name: model.expect_string(model.required(hash, 'name', path), "#{path}.name"),
            program: model.optional_string(hash, 'program', path),
            cid: model.optional_string(hash, 'cid', path),
            widths: read_optional_number_list(hash, 'widths', path),
            to_unicode: model.optional_string(hash, 'to_unicode', path),
            subset: model.optional_boolean(hash, 'subset', path),
            embedded: model.optional_boolean(hash, 'embedded', path)
          )
        end

        def read_optional_number_list(hash, key, path)
          value = hash[key]
          return nil if value.nil?

          list(value, "#{path}.#{key}") do |item, p|
            ModelLanguage::Contract.expect_number(item, p)
          end
        end

        def read_images(value, path)
          model = ModelLanguage::Contract
          return nil if value.nil?

          hash = model.expect_hash(value, path)
          hash.each_with_object({}) do |(key, item), out|
            out[key_string(key, path)] = image_resource(item, "#{path}.#{key}")
          end
        end

        def image_resource(value, path)
          model = ModelLanguage::Contract
          hash = model.expect_hash(value, path)
          model.expect_fields(hash, ['format', 'ref', 'width', 'height'], path)
          ImageResource.new(
            format: model.expect_enum(model.required(hash, 'format', path), IMAGE_FORMATS,
                                      "#{path}.format"),
            image_ref: model.expect_string(model.required(hash, 'ref', path), "#{path}.ref"),
            width: model.optional_integer(hash, 'width', path),
            height: model.optional_integer(hash, 'height', path)
          )
        end

        def read_colours(value, path)
          model = ModelLanguage::Contract
          return nil if value.nil?

          model.expect_hash(value, path).each_with_object({}) do |(key, item), out|
            out[key_string(key, path)] = model.expect_string(item, "#{path}.#{key}")
          end
        end

        def key_string(key, path)
          return key if key.is_a?(String)

          raise LanguageError, "#{path}: resource keys must be strings, got #{key.class}"
        end
      end
    end
  end
end
