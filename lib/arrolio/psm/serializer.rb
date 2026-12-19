# frozen_string_literal: true

module Arrolio
  module Psm
    # Projects the PSM model to the JSON contract (schemas/psm.schema.json).
    # Serialization lives here as a codec, not as methods on the model structs.
    module Serializer
      module_function

      def to_h(document)
        {
          'schema' => SCHEMA,
          'schema_version' => SCHEMA_VERSION,
          'document' => document_info_hash(document.document),
          'pages' => document.pages.map { |page| page_hash(page) },
          'streams' => document.streams.map { |stream| stream_hash(stream) },
          'anchors' => document.anchors.map { |anchor| anchor_hash(anchor) },
          'structure' => struct_node_hash(document.structure),
          'annotations' => document.annotations.map { |annotation| placed_annotation_hash(annotation) },
          'diagnostics' => document.diagnostics.map { |diagnostic| diagnostic_hash(diagnostic) }
        }
      end

      def to_json(document)
        Harness::LayoutJsonDiff.canonical_json(to_h(document))
      end

      def document_info_hash(info)
        compact('id' => info.id, 'title' => info.title.to_s, 'lang' => info.lang.to_s,
                'direction' => info.direction.to_s)
      end

      def page_hash(page)
        compact(
          'id' => page.id,
          'number' => page.number.to_i,
          'page_master' => page.page_master.to_s,
          'media_box' => rect_hash(page.media_box),
          'crop_box' => page.crop_box && rect_hash(page.crop_box),
          'bleed_box' => page.bleed_box && rect_hash(page.bleed_box),
          'rotation' => page.rotation,
          'regions' => page.regions.map { |region| region_hash(region) },
          'character_grid' => page.character_grid && character_grid_hash(page.character_grid)
        )
      end

      def region_hash(region)
        {
          'name' => region.name.to_s,
          'rect' => rect_hash(region.rect),
          'items' => region.items.map { |item| box_hash(item) }
        }
      end

      def box_hash(box)
        case box
        when TextBlock then text_block_hash(box)
        when Image then image_hash(box)
        when Path then path_hash(box)
        when Group then group_hash(box)
        else raise ArgumentError, "unknown PSM box: #{box.class}"
        end
      end

      def text_block_hash(block)
        compact(
          'type' => 'text_block',
          'id' => block.id,
          'role' => block.role,
          'rect' => rect_hash(block.rect),
          'lines' => block.lines.map { |line| line_hash(line) },
          'style' => style_hash(block.style),
          'character_grid' => block.character_grid && character_grid_hash(block.character_grid)
        )
      end

      def line_hash(line)
        compact(
          'type' => 'line',
          'id' => line.id,
          'baseline' => point_hash(line.baseline),
          'size' => size_hash(line.extent),
          'items' => line.items.map { |run| text_run_hash(run) },
          'align' => line.align
        )
      end

      def text_run_hash(run)
        hash = compact(
          'type' => 'text_run',
          'id' => run.id,
          'font' => run.font.to_s,
          'size' => run.font_size.to_f,
          'text' => run.text,
          'glyphs' => run.glyphs,
          'advances' => run.advances&.map(&:to_f),
          'offsets' => run.offsets&.map { |offset| point_hash(offset) },
          'direction' => run.direction.to_s,
          'orientation' => run.orientation.to_s,
          'style' => style_hash(run.style)
        )
        hash['decorations'] = run.decorations.map { |d| decoration_hash(d) } if run.decorations
        hash
      end

      def decoration_hash(decoration)
        compact('kind' => decoration.kind.to_s, 'side' => decoration.side&.to_s,
                'style' => style_hash(decoration.style))
      end

      def image_hash(box)
        compact('type' => 'image', 'id' => box.id, 'role' => box.role,
                'rect' => rect_hash(box.rect), 'image' => image_ref_hash(box.image),
                'style' => style_hash(box.style))
      end

      def image_ref_hash(image_ref)
        compact('resource' => image_ref.resource.to_s, 'alt' => image_ref.alt,
                'width' => image_ref.width&.to_f, 'height' => image_ref.height&.to_f)
      end

      def path_hash(box)
        compact('type' => 'path', 'id' => box.id, 'role' => box.role,
                'rect' => box.rect && rect_hash(box.rect),
                'path' => box.path.map { |command| command_hash(command) },
                'style' => style_hash(box.style))
      end

      def command_hash(command)
        hash = { 'op' => command.op.to_s }
        if command.points && !command.points.empty?
          hash['points'] = command.points.map { |x, y| [x.to_f, y.to_f] }
        end
        hash
      end

      def group_hash(box)
        compact('type' => 'group', 'id' => box.id, 'role' => box.role,
                'rect' => rect_hash(box.rect),
                'children' => box.children.map { |child| box_hash(child) },
                'style' => style_hash(box.style))
      end

      def stream_hash(stream)
        compact('id' => stream.id, 'flow' => stream.flow.to_s,
                'source' => stream.source,
                'fragments' => stream.fragments.map { |fragment| fragment_hash(fragment) })
      end

      def fragment_hash(fragment)
        compact('id' => fragment.id, 'page' => fragment.page.to_i,
                'region' => fragment.region.to_s,
                'item_range' => range_array(fragment.item_range),
                'break' => fragment.break_kind.to_s)
      end

      def struct_node_hash(node)
        compact(
          'id' => node.id,
          'role' => node.role.to_s,
          'namespace' => node.namespace.to_s,
          'children' => node.children.map do |child|
            child.is_a?(BoxRef) ? { 'box' => child.box_id.to_s } : struct_node_hash(child)
          end,
          'alt' => node.alt, 'actual_text' => node.actual_text, 'lang' => node.lang
        )
      end

      def anchor_hash(anchor)
        compact(
          'id' => anchor.id,
          'source' => {
            'node' => anchor.source.node.to_s,
            'offset_range' => range_array(anchor.source.offset_range)
          },
          'page' => anchor.page.to_i,
          'box' => anchor.box_id.to_s,
          'glyph_range' => anchor.glyph_range && range_array(anchor.glyph_range),
          'kind' => anchor.kind.to_s
        )
      end

      def placed_annotation_hash(annotation)
        compact(
          'annotation' => annotation.annotation.to_s,
          'kind' => annotation.kind.to_s,
          'layer' => annotation.layer,
          'anchor' => annotation.anchor.to_s,
          'base_range' => annotation.base_range && range_array(annotation.base_range),
          'lane' => annotation.lane.to_s,
          'rect' => rect_hash(annotation.rect),
          'orientation' => annotation.orientation&.to_s,
          'continuation' => annotation.continuation
        )
      end

      def diagnostic_hash(diagnostic)
        compact('code' => diagnostic.code.to_s, 'severity' => diagnostic.severity.to_s,
                'message' => diagnostic.message.to_s, 'source' => diagnostic.source)
      end

      def character_grid_hash(grid)
        {
          'char_pitch' => grid.char_pitch.to_f,
          'line_pitch' => grid.line_pitch.to_f,
          'chars_per_line' => grid.chars_per_line.to_i,
          'lines_per_page' => grid.lines_per_page.to_i
        }
      end

      def point_hash(point)
        { 'x' => point.x.to_f, 'y' => point.y.to_f }
      end

      def size_hash(size)
        { 'width' => size.width.to_f, 'height' => size.height.to_f }
      end

      def rect_hash(rect)
        { 'x' => rect.x.to_f, 'y' => rect.y.to_f,
          'width' => rect.width.to_f, 'height' => rect.height.to_f }
      end

      def style_hash(style)
        return nil if style.nil?
        return style.transform_keys(&:to_s) unless style.is_a?(Hash)

        style.each_with_object({}) do |(key, value), out|
          out[key.to_s] = value.is_a?(Symbol) ? value.to_s : value
        end
      end

      def range_array(range)
        [range[0].to_i, range[1].to_i]
      end

      def compact(hash)
        hash.compact
      end
    end
  end
end
