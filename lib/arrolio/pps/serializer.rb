# frozen_string_literal: true

module Arrolio
  module Pps
    # Projects the PPS model to the JSON contract (schemas/pps.schema.json).
    module Serializer
      module_function

      def to_h(presentation)
        {
          'schema' => SCHEMA,
          'schema_version' => SCHEMA_VERSION,
          'page' => page_ref_hash(presentation.page),
          'ops' => presentation.ops.map { |op| op_hash(op) },
          'resources' => resources_hash(presentation.resources)
        }
      end

      def to_json(presentation)
        Harness::LayoutJsonDiff.canonical_json(to_h(presentation))
      end

      def page_ref_hash(page)
        compact('number' => page.number.to_i, 'page_master' => page.page_master)
      end

      def op_hash(op)
        case op
        when DrawOp then { 'op' => 'draw', 'body' => draw_body_hash(op.body) }
        when GlyphTextOp then { 'op' => 'glyph_text', 'run' => glyph_run_hash(op.run) }
        when BeginMarkedContentOp
          { 'op' => 'begin_marked_content', 'tag' => op.tag,
            'mcid' => op.mcid.to_i, 'struct_id' => op.struct_id }
        when EndMarkedContentOp then { 'op' => 'end_marked_content' }
        when BeginAnnotationOp
          compact('op' => 'begin_annotation', 'kind' => op.kind,
                  'id' => op.annotation_id, 'rect' => op.rect && rect_hash(op.rect),
                  'struct_parent' => op.struct_parent, 'target' => op.target)
        when EndAnnotationOp
          compact('op' => 'end_annotation', 'id' => op.annotation_id)
        else
          raise ArgumentError, "unknown PPS op: #{op.class}"
        end
      end

      def draw_body_hash(body)
        case body
        when ShapeDraw
          compact('kind' => 'shape', 'shape' => body.shape, 'rect' => rect_hash(body.rect),
                  'style' => style_hash(body.style))
        when PathDraw
          compact('kind' => 'path', 'path' => body.path.map { |cmd| command_hash(cmd) },
                  'style' => style_hash(body.style))
        when ImageDraw
          { 'kind' => 'image', 'image' => body.image, 'rect' => rect_hash(body.rect) }
        else
          raise ArgumentError, "unknown PPS draw body: #{body.class}"
        end
      end

      def command_hash(command)
        hash = { 'op' => command.op.to_s }
        if command.points && !command.points.empty?
          hash['points'] = command.points.map { |x, y| [x.to_f, y.to_f] }
        end
        hash
      end

      def glyph_run_hash(run)
        compact(
          'font' => run.font.to_s,
          'id' => run.id,
          'anchors' => run.anchors,
          'glyphs' => run.glyphs,
          'text' => run.text,
          'advances' => run.advances&.map(&:to_f),
          'offsets' => run.offsets&.map { |point| { 'x' => point.x.to_f, 'y' => point.y.to_f } },
          'direction' => run.direction.to_s,
          'orientation' => run.orientation.to_s,
          'baseline' => { 'x' => run.baseline.x.to_f, 'y' => run.baseline.y.to_f },
          'size' => run.font_size&.to_f,
          'style' => style_hash(run.style)
        )
      end

      def resources_hash(resources)
        compact(
          'fonts' => resources.fonts && resources.fonts.transform_values { |font| font_hash(font) },
          'images' => resources.images && resources.images.transform_values { |img| image_hash(img) },
          'colours' => resources.colours
        )
      end

      def font_hash(font)
        compact('name' => font.name.to_s, 'program' => font.program, 'cid' => font.cid,
                'widths' => font.widths, 'to_unicode' => font.to_unicode,
                'subset' => font.subset, 'embedded' => font.embedded)
      end

      def image_hash(image)
        compact('format' => image.format.to_s, 'ref' => image.image_ref.to_s,
                'width' => image.width, 'height' => image.height)
      end

      def rect_hash(rect)
        { 'x' => rect.x.to_f, 'y' => rect.y.to_f,
          'width' => rect.width.to_f, 'height' => rect.height.to_f }
      end

      def style_hash(style)
        return nil if style.nil?

        style.each_with_object({}) do |(key, value), out|
          out[key.to_s] = value.is_a?(Symbol) ? value.to_s : value
        end
      end

      def compact(hash)
        hash.compact
      end
    end
  end
end
