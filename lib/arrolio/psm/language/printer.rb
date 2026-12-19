# frozen_string_literal: true

module Arrolio
  module Psm
    module Language
      # Prints a typed PSM model in the canonical PSM language, mirroring
      # the Rust crate's canonical field order and word-vs-quoted rules.
      module Printer
        module_function

        def print(document)
          unless document.is_a?(LayoutDocument)
            raise LanguageError, "expected LayoutDocument, got #{document.class}"
          end

          fields = [
            ['document', ModelLanguage::MapValue.new(fields: document_fields(document.document))],
            ['pages', list(document.pages, 'pages') { |page, path| page_value(page, path) }],
            ['streams', list(document.streams, 'streams') do |stream, path|
              stream_value(stream, path)
            end],
            ['anchors', list(document.anchors, 'anchors') do |anchor, path|
              anchor_value(anchor, path)
            end],
            ['structure', struct_node_value(document.structure, 'structure')],
            ['annotations', list(document.annotations, 'annotations') do |item, path|
              annotation_value(item, path)
            end],
            ['diagnostics', list(document.diagnostics, 'diagnostics') do |item, path|
              diagnostic_value(item, path)
            end]
          ]
          ModelLanguage.print_document(
            ModelLanguage::Document.new(dialect: 'psm', version: SCHEMA_VERSION, fields: fields)
          )
        end

        def list(items, path)
          unless items.is_a?(Array)
            raise LanguageError, "#{path}: expected a list, got #{items.class}"
          end

          items.each_with_index.map { |item, index| yield(item, "#{path}[#{index}]") }
        end

        def document_fields(info, path = 'document')
          require_class(info, DocumentInfo, path)
          fields = []
          push_string(fields, 'id', info.id, "#{path}.id")
          fields << ['title', ModelLanguage.string_value(info.title, "#{path}.title")]
          fields << ['lang', ModelLanguage.string_value(info.lang, "#{path}.lang")]
          fields << ['direction', ModelLanguage.word_or_quoted(
            enum_text(info.direction, ['ltr', 'rtl'], "#{path}.direction")
          )]
          fields
        end

        def page_value(page, path)
          require_class(page, Page, path)
          fields = []
          push_string(fields, 'id', page.id, "#{path}.id")
          fields << ['number', ModelLanguage.integer_value(page.number, "#{path}.number")]
          fields << ['page_master', ModelLanguage.string_value(page.page_master, "#{path}.page_master")]
          fields << ['media_box', ModelLanguage.rect_value(page.media_box, "#{path}.media_box")]
          if page.crop_box
            fields << ['crop_box', ModelLanguage.rect_value(page.crop_box, "#{path}.crop_box")]
          end
          if page.bleed_box
            fields << ['bleed_box', ModelLanguage.rect_value(page.bleed_box, "#{path}.bleed_box")]
          end
          unless page.rotation.nil?
            fields << ['rotation', ModelLanguage.integer_value(page.rotation, "#{path}.rotation")]
          end
          fields << ['regions', list(page.regions, "#{path}.regions") do |region, p|
            region_value(region, p)
          end]
          if page.character_grid
            fields << ['character_grid',
                       ModelLanguage.grid_value(page.character_grid, "#{path}.character_grid")]
          end
          ModelLanguage::Form.new(name: 'page', fields: fields)
        end

        def region_value(region, path)
          require_class(region, Region, path)
          fields = [
            ['name', ModelLanguage.string_value(region.name, "#{path}.name")],
            ['rect', ModelLanguage.rect_value(region.rect, "#{path}.rect")],
            ['items', list(region.items, "#{path}.items") { |item, p| box_value(item, p) }]
          ]
          ModelLanguage::Form.new(name: 'region', fields: fields)
        end

        def box_value(box, path)
          case box
          when TextBlock then text_block_value(box, path)
          when Image then image_value(box, path)
          when Path then path_value(box, path)
          when Group then group_value(box, path)
          else
            raise LanguageError, "#{path}: unsupported PSM box #{box.class}"
          end
        end

        def text_block_value(block, path)
          require_class(block, TextBlock, path)
          fields = []
          fields << ['id', ModelLanguage.string_value(block.id, "#{path}.id")]
          push_string(fields, 'role', block.role, "#{path}.role")
          fields << ['rect', ModelLanguage.rect_value(block.rect, "#{path}.rect")]
          fields << ['lines', list(block.lines, "#{path}.lines") { |line, p| line_value(line, p) }]
          fields << ['style', ModelLanguage.style_value(block.style, "#{path}.style")] if block.style
          if block.character_grid
            fields << ['character_grid',
                       ModelLanguage.grid_value(block.character_grid, "#{path}.character_grid")]
          end
          ModelLanguage::Form.new(name: 'text_block', fields: fields)
        end

        def line_value(line, path)
          require_class(line, Line, path)
          fields = []
          fields << ['id', ModelLanguage.string_value(line.id, "#{path}.id")]
          fields << ['baseline', ModelLanguage.point_value(line.baseline, "#{path}.baseline")]
          fields << ['size', ModelLanguage.size_value(line.extent, "#{path}.size")]
          fields << ['items', list(line.items, "#{path}.items") { |run, p| run_value(run, p) }]
          unless line.align.nil?
            fields << ['align', ModelLanguage.word_or_quoted(
              enum_text(line.align, ALIGNMENTS, "#{path}.align")
            )]
          end
          ModelLanguage::Form.new(name: 'line', fields: fields)
        end

        def run_value(run, path)
          require_class(run, TextRun, path)
          text_run_value(run, path)
        end

        def text_run_value(run, path)
          fields = []
          fields << ['id', ModelLanguage.string_value(run.id, "#{path}.id")]
          fields << ['font', ModelLanguage.string_value(run.font, "#{path}.font")]
          fields << ['size', ModelLanguage.float_value(run.font_size, "#{path}.size")]
          fields << ['text', ModelLanguage.string_value(run.text, "#{path}.text")] unless run.text.nil?
          if run.glyphs
            fields << ['glyphs', list(run.glyphs, "#{path}.glyphs") do |glyph, p|
              ModelLanguage.integer_value(glyph, p)
            end]
          end
          if run.advances
            fields << ['advances', list(run.advances, "#{path}.advances") do |advance, p|
              ModelLanguage.float_value(advance, p)
            end]
          end
          if run.offsets
            fields << ['offsets', list(run.offsets, "#{path}.offsets") do |offset, p|
              ModelLanguage.point_value(offset, p)
            end]
          end
          fields << ['direction', word(run.direction, DIRECTIONS, "#{path}.direction")]
          fields << ['orientation', word(run.orientation, ORIENTATIONS, "#{path}.orientation")]
          fields << ['style', ModelLanguage.style_value(run.style, "#{path}.style")] if run.style
          if run.decorations
            fields << ['decorations', list(run.decorations, "#{path}.decorations") do |dec, p|
              decoration_value(dec, p)
            end]
          end
          ModelLanguage::Form.new(name: 'text_run', fields: fields)
        end

        def decoration_value(decoration, path)
          require_class(decoration, RunDecoration, path)
          hash = { 'kind' => enum_text(decoration.kind, DECORATION_KINDS, "#{path}.kind") }
          hash['side'] = enum_text(decoration.side, DECORATION_SIDES, "#{path}.side") if decoration.side
          hash['style'] = decoration.style if decoration.style
          ModelLanguage.sorted_json_value(hash)
        end

        def image_value(image, path)
          require_class(image, Image, path)
          fields = []
          fields << ['id', ModelLanguage.string_value(image.id, "#{path}.id")]
          push_string(fields, 'role', image.role, "#{path}.role")
          fields << ['rect', ModelLanguage.rect_value(image.rect, "#{path}.rect")]
          fields << ['image', image_ref_value(image.image, "#{path}.image")]
          fields << ['style', ModelLanguage.style_value(image.style, "#{path}.style")] if image.style
          ModelLanguage::Form.new(name: 'image', fields: fields)
        end

        def image_ref_value(image_ref, path)
          require_class(image_ref, ImageRef, path)
          fields = [['resource', ModelLanguage.string_value(image_ref.resource, "#{path}.resource")]]
          push_string(fields, 'alt', image_ref.alt, "#{path}.alt")
          push_float(fields, 'width', image_ref.width, "#{path}.width")
          push_float(fields, 'height', image_ref.height, "#{path}.height")
          ModelLanguage::MapValue.new(fields: fields)
        end

        def path_value(path_node, path)
          require_class(path_node, Path, path)
          fields = []
          fields << ['id', ModelLanguage.string_value(path_node.id, "#{path}.id")]
          push_string(fields, 'role', path_node.role, "#{path}.role")
          if path_node.rect
            fields << ['rect', ModelLanguage.rect_value(path_node.rect, "#{path}.rect")]
          end
          fields << ['path', list(path_node.path, "#{path}.path") do |command, p|
            ModelLanguage.path_command_value(command, p)
          end]
          if path_node.style
            fields << ['style', ModelLanguage.style_value(path_node.style, "#{path}.style")]
          end
          ModelLanguage::Form.new(name: 'path', fields: fields)
        end

        def group_value(group, path)
          require_class(group, Group, path)
          fields = []
          fields << ['id', ModelLanguage.string_value(group.id, "#{path}.id")]
          push_string(fields, 'role', group.role, "#{path}.role")
          fields << ['rect', ModelLanguage.rect_value(group.rect, "#{path}.rect")]
          fields << ['children', list(group.children, "#{path}.children") do |child, p|
            box_value(child, p)
          end]
          fields << ['style', ModelLanguage.style_value(group.style, "#{path}.style")] if group.style
          ModelLanguage::Form.new(name: 'group', fields: fields)
        end

        def stream_value(stream, path)
          require_class(stream, Stream, path)
          fields = []
          fields << ['id', ModelLanguage.string_value(stream.id, "#{path}.id")]
          fields << ['flow', flow_value(stream.flow, "#{path}.flow")]
          unless stream.source.nil?
            fields << ['source', content_ref_value(stream.source, "#{path}.source")]
          end
          fields << ['fragments', list(stream.fragments, "#{path}.fragments") do |frag, p|
            fragment_value(frag, p)
          end]
          ModelLanguage::Form.new(name: 'stream', fields: fields)
        end

        def flow_value(flow, path)
          text = ModelLanguage.string_value(flow, path)
          raise LanguageError, "#{path}: invalid flow `#{text}`" unless FLOW_PATTERN.match?(text)

          ModelLanguage.word_or_quoted(text)
        end

        def content_ref_value(source, path)
          if source.is_a?(String) || source.is_a?(Symbol)
            return ModelLanguage.string_value(source, path)
          end

          hash = require_hash(source, path)
          data = hash.each_with_object({}) { |(key, value), out| out[key.to_s] = value }
          unknown = data.keys - ['node', 'offset_range']
          unless unknown.empty?
            raise LanguageError, "#{path}: unknown field `#{unknown.first}`"
          end

          fields = []
          unless data['node'].nil?
            fields << ['node', ModelLanguage.string_value(data['node'], "#{path}.node")]
          end
          unless data['offset_range'].nil?
            fields << ['offset_range',
                       ModelLanguage.range_value(data['offset_range'], "#{path}.offset_range")]
          end
          ModelLanguage::MapValue.new(fields: fields)
        end

        def fragment_value(fragment, path)
          require_class(fragment, Fragment, path)
          fields = []
          push_string(fields, 'id', fragment.id, "#{path}.id")
          fields << ['page', ModelLanguage.integer_value(fragment.page, "#{path}.page")]
          fields << ['region', ModelLanguage.string_value(fragment.region, "#{path}.region")]
          fields << ['item_range',
                     ModelLanguage.range_value(fragment.item_range, "#{path}.item_range")]
          fields << ['break', word(fragment.break_kind, BREAK_KINDS, "#{path}.break")]
          ModelLanguage::Form.new(name: 'fragment', fields: fields)
        end

        def anchor_value(anchor, path)
          require_class(anchor, Anchor, path)
          fields = []
          push_string(fields, 'id', anchor.id, "#{path}.id")
          fields << ['source', anchor_source_value(anchor.source, "#{path}.source")]
          fields << ['page', ModelLanguage.integer_value(anchor.page, "#{path}.page")]
          fields << ['box', ModelLanguage.string_value(anchor.box_id, "#{path}.box")]
          if anchor.glyph_range
            fields << ['glyph_range',
                       ModelLanguage.range_value(anchor.glyph_range, "#{path}.glyph_range")]
          end
          fields << ['kind', word(anchor.kind, ANCHOR_KINDS, "#{path}.kind")]
          ModelLanguage::Form.new(name: 'anchor', fields: fields)
        end

        def anchor_source_value(source, path)
          require_class(source, AnchorSource, path)
          ModelLanguage::MapValue.new(fields: [
            ['node', ModelLanguage.string_value(source.node, "#{path}.node")],
            ['offset_range',
             ModelLanguage.range_value(source.offset_range, "#{path}.offset_range")]
          ])
        end

        def struct_node_value(node, path)
          require_class(node, StructNode, path)
          fields = [
            ['id', ModelLanguage.string_value(node.id, "#{path}.id")],
            ['role', ModelLanguage.string_value(node.role, "#{path}.role")],
            ['namespace', word(node.namespace, NAMESPACES, "#{path}.namespace")],
            ['children', list(node.children, "#{path}.children") do |child, p|
              struct_child_value(child, p)
            end]
          ]
          push_string(fields, 'alt', node.alt, "#{path}.alt")
          push_string(fields, 'actual_text', node.actual_text, "#{path}.actual_text")
          push_string(fields, 'lang', node.lang, "#{path}.lang")
          ModelLanguage::Form.new(name: 'structure', fields: fields)
        end

        def struct_child_value(child, path)
          if child.is_a?(BoxRef)
            return ModelLanguage::Form.new(name: 'box_ref', fields: [
              ['box', ModelLanguage.string_value(child.box_id, "#{path}.box")]
            ])
          end
          struct_node_value(child, path)
        end

        def annotation_value(annotation, path)
          require_class(annotation, PlacedAnnotation, path)
          fields = [
            ['annotation',
             ModelLanguage.string_value(annotation.annotation, "#{path}.annotation")],
            ['kind', ModelLanguage.word_or_quoted(
              ModelLanguage.string_value(annotation.kind, "#{path}.kind")
            )]
          ]
          push_string(fields, 'layer', annotation.layer, "#{path}.layer")
          fields << ['anchor', ModelLanguage.string_value(annotation.anchor, "#{path}.anchor")]
          if annotation.base_range
            fields << ['base_range',
                       ModelLanguage.range_value(annotation.base_range, "#{path}.base_range")]
          end
          fields << ['lane', ModelLanguage.word_or_quoted(
            ModelLanguage.string_value(annotation.lane, "#{path}.lane")
          )]
          fields << ['rect', ModelLanguage.rect_value(annotation.rect, "#{path}.rect")]
          unless annotation.orientation.nil?
            fields << ['orientation',
                       word(annotation.orientation, ORIENTATIONS, "#{path}.orientation")]
          end
          unless annotation.continuation.nil?
            fields << ['continuation', boolean_value(annotation.continuation,
                                                     "#{path}.continuation")]
          end
          ModelLanguage::Form.new(name: 'annotation', fields: fields)
        end

        def diagnostic_value(diagnostic, path)
          require_class(diagnostic, Diagnostic, path)
          fields = [
            ['code', ModelLanguage.word_or_quoted(
              ModelLanguage.string_value(diagnostic.code, "#{path}.code")
            )],
            ['severity', word(diagnostic.severity, SEVERITIES, "#{path}.severity")],
            ['message', ModelLanguage.string_value(diagnostic.message, "#{path}.message")]
          ]
          unless diagnostic.source.nil?
            fields << ['source', diagnostic_source_value(diagnostic.source, "#{path}.source")]
          end
          ModelLanguage::Form.new(name: 'diagnostic', fields: fields)
        end

        def diagnostic_source_value(source, path)
          if source.is_a?(String) || source.is_a?(Symbol)
            return ModelLanguage.string_value(source, path)
          end

          require_hash(source, path)
          ModelLanguage.sorted_json_value(source)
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

        def push_float(fields, key, value, path)
          fields << [key, ModelLanguage.float_value(value, path)] unless value.nil?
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
