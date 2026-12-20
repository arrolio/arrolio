# frozen_string_literal: true

module Arrolio
  module Pps
    module Language
      # Prints a typed PPS model in the canonical PPS language, mirroring
      # the Rust crate's canonical field order and word-vs-quoted rules.
      module Printer
        module_function

        def print(presentation)
          unless presentation.is_a?(PagePresentation)
            raise LanguageError, "expected PagePresentation, got #{presentation.class}"
          end

          fields = [
            ['page', page_ref_value(presentation.page, 'page')],
            ['ops', list(presentation.ops, 'ops') { |op, path| op_value(op, path) }],
            ['resources', resources_value(presentation.resources, 'resources')]
          ]
          ModelLanguage.print_document(
            ModelLanguage::Document.new(dialect: 'pps', version: SCHEMA_VERSION, fields: fields)
          )
        end

        def list(items, path)
          unless items.is_a?(Array)
            raise LanguageError, "#{path}: expected a list, got #{items.class}"
          end

          items.each_with_index.map { |item, index| yield(item, "#{path}[#{index}]") }
        end

        def page_ref_value(page, path)
          require_class(page, PageRef, path)
          fields = [['number', ModelLanguage.integer_value(page.number, "#{path}.number")]]
          push_string(fields, 'page_master', page.page_master, "#{path}.page_master")
          ModelLanguage::MapValue.new(fields: fields)
        end

        def resources_value(resources, path)
          require_class(resources, Resources, path)
          fields = []
          if resources.fonts
            fields << ['fonts', fonts_value(resources.fonts, "#{path}.fonts")]
          end
          if resources.images
            fields << ['images', images_value(resources.images, "#{path}.images")]
          end
          if resources.colours
            fields << ['colours', colours_value(resources.colours, "#{path}.colours")]
          end
          ModelLanguage::MapValue.new(fields: fields)
        end

        def fonts_value(fonts, path)
          require_hash(fonts, path)
          fields = sorted_entries(fonts).map do |key, font|
            [key, font_resource_value(font, "#{path}.#{key}")]
          end
          ModelLanguage::MapValue.new(fields: fields)
        end

        def images_value(images, path)
          require_hash(images, path)
          fields = sorted_entries(images).map do |key, image|
            [key, image_resource_value(image, "#{path}.#{key}")]
          end
          ModelLanguage::MapValue.new(fields: fields)
        end

        def colours_value(colours, path)
          require_hash(colours, path)
          fields = sorted_entries(colours).map do |key, colour|
            [key, ModelLanguage.string_value(colour, "#{path}.#{key}")]
          end
          ModelLanguage::MapValue.new(fields: fields)
        end

        def sorted_entries(hash)
          hash.map { |key, value| [key.to_s, value] }.sort_by(&:first)
        end

        def font_resource_value(font, path)
          require_class(font, FontResource, path)
          fields = [['name', ModelLanguage.string_value(font.name, "#{path}.name")]]
          push_string(fields, 'program', font.program, "#{path}.program")
          push_string(fields, 'cid', font.cid, "#{path}.cid")
          if font.widths
            fields << ['widths', list(font.widths, "#{path}.widths") do |width, p|
              ModelLanguage.float_value(width, p)
            end]
          end
          push_string(fields, 'to_unicode', font.to_unicode, "#{path}.to_unicode")
          fields << ['subset', boolean_value(font.subset, "#{path}.subset")] unless font.subset.nil?
          unless font.embedded.nil?
            fields << ['embedded', boolean_value(font.embedded, "#{path}.embedded")]
          end
          ModelLanguage::MapValue.new(fields: fields)
        end

        def image_resource_value(image, path)
          require_class(image, ImageResource, path)
          fields = [
            ['format', word(image.format, IMAGE_FORMATS, "#{path}.format")],
            ['ref', ModelLanguage.string_value(image.image_ref, "#{path}.ref")]
          ]
          unless image.width.nil?
            fields << ['width', ModelLanguage.integer_value(image.width, "#{path}.width")]
          end
          unless image.height.nil?
            fields << ['height', ModelLanguage.integer_value(image.height, "#{path}.height")]
          end
          ModelLanguage::MapValue.new(fields: fields)
        end

        def op_value(op, path)
          case op
          when DrawOp then draw_op_value(op, path)
          when GlyphTextOp then glyph_text_op_value(op, path)
          when BeginMarkedContentOp then begin_marked_content_op_value(op, path)
          when EndMarkedContentOp then ModelLanguage::Form.new(name: 'end_marked_content', fields: [])
          when BeginAnnotationOp then begin_annotation_op_value(op, path)
          when EndAnnotationOp then end_annotation_op_value(op, path)
          else raise LanguageError, "#{path}: unsupported PPS op #{op.class}"
          end
        end

        def draw_op_value(op, path)
          body = op.body
          case body
          when ShapeDraw then draw_shape_value(body, path)
          when PathDraw then draw_path_value(body, path)
          when ImageDraw then draw_image_value(body, path)
          else raise LanguageError, "#{path}: unsupported PPS draw body #{body.class}"
          end
        end

        def draw_shape_value(shape, path)
          require_class(shape, ShapeDraw, path)
          fields = [
            ['shape', word(shape.shape, SHAPE_KINDS, "#{path}.shape")],
            ['rect', ModelLanguage.rect_value(shape.rect, "#{path}.rect")]
          ]
          fields << ['style', ModelLanguage.style_value(shape.style, "#{path}.style")] if shape.style
          ModelLanguage::Form.new(name: 'draw_shape', fields: fields)
        end

        def draw_path_value(path_draw, path)
          require_class(path_draw, PathDraw, path)
          fields = [['path', list(path_draw.path, "#{path}.path") do |command, p|
            ModelLanguage.path_command_value(command, p)
          end]]
          if path_draw.style
            fields << ['style', ModelLanguage.style_value(path_draw.style, "#{path}.style")]
          end
          ModelLanguage::Form.new(name: 'draw_path', fields: fields)
        end

        def draw_image_value(image, path)
          require_class(image, ImageDraw, path)
          ModelLanguage::Form.new(name: 'draw_image', fields: [
            ['image', ModelLanguage.string_value(image.image, "#{path}.image")],
            ['rect', ModelLanguage.rect_value(image.rect, "#{path}.rect")]
          ])
        end

        def glyph_text_op_value(op, path)
          require_class(op, GlyphTextOp, path)
          ModelLanguage::Form.new(name: 'glyph_text',
                                  fields: glyph_run_fields(op.run, "#{path}.run"))
        end

        def glyph_run_fields(run, path)
          require_class(run, GlyphRun, path)
          fields = [['font', ModelLanguage.string_value(run.font, "#{path}.font")]]
          unless run.id.nil?
            fields << ['id', ModelLanguage.string_value(run.id, "#{path}.id")]
          end
          if run.anchors
            fields << ['anchors', list(run.anchors, "#{path}.anchors") do |anchor, p|
              ModelLanguage.string_value(anchor, p)
            end]
          end
          if run.glyphs
            fields << ['glyphs', list(run.glyphs, "#{path}.glyphs") do |glyph, p|
              ModelLanguage.integer_value(glyph, p)
            end]
          end
          unless run.text.nil?
            fields << ['text', ModelLanguage.string_value(run.text, "#{path}.text")]
          end
          fields << ['advances', list(require_advances(run, path), "#{path}.advances") do |adv, p|
            ModelLanguage.float_value(adv, p)
          end]
          if run.offsets
            fields << ['offsets', list(run.offsets, "#{path}.offsets") do |offset, p|
              ModelLanguage.point_value(offset, p)
            end]
          end
          fields << ['direction', word(run.direction, DIRECTIONS, "#{path}.direction")]
          fields << ['orientation', word(run.orientation, ORIENTATIONS, "#{path}.orientation")]
          fields << ['baseline', ModelLanguage.point_value(run.baseline, "#{path}.baseline")]
          unless run.font_size.nil?
            fields << ['size', ModelLanguage.float_value(run.font_size, "#{path}.size")]
          end
          fields << ['style', ModelLanguage.style_value(run.style, "#{path}.style")] if run.style
          fields
        end

        def require_advances(run, path)
          return run.advances if run.advances.is_a?(Array)

          raise LanguageError, "#{path}.advances: expected a list, got #{run.advances.inspect}"
        end

        def begin_marked_content_op_value(op, path)
          require_class(op, BeginMarkedContentOp, path)
          ModelLanguage::Form.new(name: 'begin_marked_content', fields: [
            ['tag', ModelLanguage.string_value(op.tag, "#{path}.tag")],
            ['mcid', ModelLanguage.integer_value(op.mcid, "#{path}.mcid")],
            ['struct_id', ModelLanguage.string_value(op.struct_id, "#{path}.struct_id")]
          ])
        end

        def begin_annotation_op_value(op, path)
          require_class(op, BeginAnnotationOp, path)
          fields = [['kind', word(op.kind, ANNOTATION_KINDS, "#{path}.kind")]]
          push_string(fields, 'id', op.annotation_id, "#{path}.id")
          if op.rect
            fields << ['rect', ModelLanguage.rect_value(op.rect, "#{path}.rect")]
          end
          unless op.struct_parent.nil?
            fields << ['struct_parent',
                       ModelLanguage.integer_value(op.struct_parent, "#{path}.struct_parent")]
          end
          unless op.target.nil?
            fields << ['target', target_value(op.target, "#{path}.target")]
          end
          ModelLanguage::Form.new(name: 'begin_annotation', fields: fields)
        end

        def end_annotation_op_value(op, path)
          require_class(op, EndAnnotationOp, path)
          fields = []
          push_string(fields, 'id', op.annotation_id, "#{path}.id")
          ModelLanguage::Form.new(name: 'end_annotation', fields: fields)
        end

        def target_value(target, path)
          if target.is_a?(String) || target.is_a?(Symbol)
            return ModelLanguage.string_value(target, path)
          end

          require_hash(target, path)
          ModelLanguage.sorted_json_value(target)
        end

        def enum_text(value, allowed, path)
          text = ModelLanguage.string_value(value, path)
          ModelLanguage::Contract.expect_enum(text, allowed, path)
          text
        end

        def word(value, allowed, path)
          ModelLanguage::Word.new(text: enum_text(value, allowed, path))
        end

        def boolean_value(value, path)
          return value if value == true || value == false

          raise LanguageError, "#{path}: expected a boolean, got #{value.inspect}"
        end

        def push_string(fields, key, value, path)
          fields << [key, ModelLanguage.string_value(value, path)] unless value.nil?
        end

        def require_class(value, klass, path)
          return value if value.is_a?(klass)

          name = klass.name.split('::').last
          raise LanguageError, "#{path}: expected #{name}, got #{value.class}"
        end

        def require_hash(value, path)
          return value if value.is_a?(Hash)

          raise LanguageError, "#{path}: expected a map, got #{value.class}"
        end
      end
    end
  end
end
