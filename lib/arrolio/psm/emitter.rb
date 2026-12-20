# frozen_string_literal: true

module Arrolio
  module Psm
    # Emits the typed Paged Stream Model from laid-out Output::Page values.
    #
    # The engine's Output geometry is PDF-style (origin bottom-left); the PSM
    # contract is canonical (origin top-left, y down, points). This is the one
    # place that conversion happens.
    module Emitter
      ALIGNMENTS = ['left', 'right', 'center', 'justify', 'start', 'end'].freeze

      module_function

      def emit(pages, document: {}, layout_spec: nil)
        diagnostics = []
        anchors = []
        annotations = []
        psm_pages = pages.map do |page|
          build_page(page, diagnostics, anchors, annotations, layout_spec)
        end
        LayoutDocument.new(
          document: build_document_info(document),
          pages: psm_pages,
          streams: build_streams(psm_pages, annotations, anchors),
          anchors: anchors,
          structure: build_structure(psm_pages),
          annotations: annotations,
          diagnostics: diagnostics
        )
      end

      def build_document_info(document)
        opts = { 'title' => 'Untitled', 'lang' => 'en', 'direction' => 'ltr' }
               .merge(stringify(document || {}))
        DocumentInfo.new(id: opts['id'], title: opts['title'].to_s,
                         lang: opts['lang'].to_s, direction: opts['direction'].to_s)
      end

      def stringify(hash)
        hash.each_with_object({}) { |(key, value), out| out[key.to_s] = value }
      end

      def build_page(page, diagnostics, anchors, annotations, layout_spec)
        height = page.height.to_f
        regions =
          page.regions.map do |name, region|
            build_region(name, region, page.number, height, diagnostics, anchors)
          end +
            page.static_regions.map do |name, region|
              build_region(name, region, page.number, height, diagnostics, anchors)
            end
        footnote_region = build_footnote_region(page, height, diagnostics, anchors,
                                                annotations, layout_spec)
        regions << footnote_region if footnote_region
        Page.new(
          id: "pg#{page.number}",
          number: page.number.to_i,
          page_master: page.template_name.to_s,
          media_box: Rect.new(x: 0.0, y: 0.0, width: page.width.to_f, height: height),
          regions: regions,
          character_grid: template_character_grid(layout_spec, page)
        )
      end

      def build_footnote_region(page, page_height, diagnostics, anchors, annotations,
                                layout_spec)
        blocks = Flowables::FootnoteMarkerFlowable.laid_out(page, layout_spec: layout_spec)
        return nil if blocks.empty?

        items = []
        counter = 0
        blocks.each_with_index do |block, index|
          ids = []
          block.boxes.each do |box|
            id = "pg#{page.number}-footnote-b#{counter}"
            counter += 1
            built = build_box(box, id, page.number, page_height, diagnostics, anchors)
            next unless built

            items << built
            ids << built.id
          end
          record_footnote_annotation(page, page_height, block, index, ids, anchors,
                                     annotations, layout_spec)
        end
        Region.new(name: 'footnote', rect: union_rect(blocks.flat_map(&:boxes), page_height),
                   items: items)
      end

      def record_footnote_annotation(page, page_height, block, index, ids, anchors,
                                     annotations, layout_spec)
        return if ids.empty?

        footnote = block.footnote
        text_length = footnote.body_text.to_s.length
        annotation_id = footnote.id || "footnote-#{page.number}-#{index + 1}"
        anchor_id = "anchor-fn-#{page.number}-#{index + 1}"
        anchors << Anchor.new(
          id: anchor_id,
          source: AnchorSource.new(node: annotation_id, offset_range: [0, text_length]),
          page: page.number, box_id: ids.first, glyph_range: [0, text_length],
          kind: 'annotation'
        )
        lane = layout_spec&.lane_for('footnote')&.lane || :annotation
        annotations << PlacedAnnotation.new(
          annotation: annotation_id, kind: 'footnote', layer: nil, anchor: anchor_id,
          base_range: nil, lane: lane.to_s, rect: union_rect(block.boxes, page_height),
          orientation: 'upright', continuation: false
        )
      end

      def union_rect(boxes, page_height)
        left = boxes.map { |b| b.x.to_f }.min
        right = boxes.map { |b| b.x.to_f + b.width.to_f }.max
        bottom = boxes.map { |b| b.y.to_f }.min
        top = boxes.map { |b| b.y.to_f + b.height.to_f }.max
        Rect.new(x: left, y: page_height - top, width: right - left, height: top - bottom)
      end

      def template_character_grid(layout_spec, page)
        return nil unless layout_spec

        template = layout_spec.page_templates[page.template_name.to_sym]
        grid = template&.character_grid
        return nil unless grid

        CharacterGrid.new(
          char_pitch: grid[:char_pitch].to_f,
          line_pitch: grid[:line_pitch].to_f,
          chars_per_line: grid[:chars_per_line].to_i,
          lines_per_page: grid[:lines_per_page].to_i
        )
      end

      def build_region(name, region, page_number, page_height, diagnostics, anchors)
        items = region.placed_boxes.each_with_index.filter_map do |box, index|
          build_box(box, "pg#{page_number}-#{name}-b#{index}", page_number, page_height,
                    diagnostics, anchors)
        end
        Region.new(
          name: name.to_s,
          rect: rect_from_bottom(region.x, region.y, region.width, region.height, page_height),
          items: items
        )
      end

      def build_box(box, id, page_number, page_height, diagnostics, anchors)
        case box.kind
        when :text then build_text_block(box, id, page_number, page_height, anchors)
        when :rect then build_rect_path(box, id, page_height)
        when :line then build_line_path(box, id, page_height)
        when :image then build_image(box, id, page_height)
        when :rotated_text then build_rotated_text(box, id, page_height)
        else
          diagnostics << Diagnostic.new(
            code: 'ARO-PSM-003',
            severity: 'error',
            message: "Unsupported placed box kind: #{box.kind.inspect}",
            source: { 'path' => id, 'page' => page_number }
          )
          nil
        end
      end

      def build_text_block(box, id, page_number, page_height, anchors)
        data = box.data
        style = data[:style]
        text_lines = Array(data[:lines])
        return nil if text_lines.empty?

        line_height = data[:line_height].to_f
        heights = data[:line_heights] || Array.new(text_lines.length, line_height)
        hanging_indent = data[:hanging_indent].to_f
        measurer = GlyphMeasurer.new(font_name: style.font_name)
        ascender = measurer.ascender(font_size: style.font_size)
        y_top = page_height - (box.y.to_f + box.height.to_f)
        x_origin = box.x.to_f
        offset = 0.0
        psm_lines = text_lines.each_with_index.map do |line, index|
          slot_height = heights[index].to_f
          drop = slot_height - line_height
          baseline_y = y_top + offset + ascender + drop
          indent = index.zero? ? 0.0 : hanging_indent
          line_x = x_origin + indent + line.x_offset
          runs = line.placed_runs.each_with_index.map do |placed, run_index|
            build_text_run(placed, "#{id}-l#{index}-r#{run_index}")
          end
          offset += slot_height
          Line.new(
            id: "#{id}-l#{index}",
            baseline: Point.new(x: line_x, y: baseline_y),
            extent: Size.new(width: line.width.to_f, height: slot_height),
            items: runs,
            align: align_name(line.align)
          )
        end
        record_text_anchor(anchors, data[:anchor_id], id, page_number, psm_lines)
        TextBlock.new(
          id: id,
          rect: rect_from_bottom(box.x, box.y, box.width, box.height, page_height),
          lines: psm_lines,
          style: style_from_definition(style)
        )
      end

      def record_text_anchor(anchors, anchor_id, box_id, page_number, psm_lines)
        return unless anchor_id

        text_length = psm_lines.sum { |line| line.items.sum { |run| run.text.to_s.length } }
        anchors << Anchor.new(
          id: "anchor-#{box_id}",
          source: AnchorSource.new(node: anchor_id.to_s, offset_range: [0, text_length]),
          page: page_number,
          box_id: box_id,
          glyph_range: [0, text_length],
          kind: 'structure'
        )
      end

      def build_text_run(placed, id)
        run = placed.run
        style = run.style
        text = run.text.to_s
        font = style.font_name.to_s
        size = style.font_size.to_f
        measurer = GlyphMeasurer.new(font_name: font)
        advances = text.each_char.map { |char| measurer.advance_width(char, font_size: size) }
        decorations = style.underline ? [RunDecoration.new(kind: 'underline', side: 'under')] : nil
        shift_y = case run.baseline_shift
                  when :sub then size * 0.2
                  when :sup then -size * 0.4
                  else 0.0
                  end
        x_offset = placed.x_offset.to_f
        offsets = if x_offset.zero? && shift_y.zero?
                    nil
                  else
                    [Point.new(x: x_offset, y: shift_y)]
                  end
        TextRun.new(
          id: id, font: font, font_size: size, text: text, advances: advances,
          offsets: offsets, direction: 'ltr', orientation: 'upright',
          style: style_from_definition(style), decorations: decorations
        )
      end

      def build_rect_path(box, id, page_height)
        rect = rect_from_bottom(box.x, box.y, box.width, box.height, page_height)
        x0 = rect.x
        y0 = rect.y
        x1 = rect.x + rect.width
        y1 = rect.y + rect.height
        path = [
          PathCommand.new(op: 'M', points: [[x0, y0]]),
          PathCommand.new(op: 'L', points: [[x1, y0]]),
          PathCommand.new(op: 'L', points: [[x1, y1]]),
          PathCommand.new(op: 'L', points: [[x0, y1]]),
          PathCommand.new(op: 'Z', points: nil)
        ]
        Path.new(id: id, rect: rect, path: path, style: stroke_style(box.data))
      end

      def build_line_path(box, id, page_height)
        data = box.data
        x1 = data[:x1].to_f
        y1 = page_height - data[:y1].to_f
        x2 = data[:x2].to_f
        y2 = page_height - data[:y2].to_f
        rect = Rect.new(x: [x1, x2].min, y: [y1, y2].min,
                        width: (x2 - x1).abs, height: (y2 - y1).abs)
        path = [
          PathCommand.new(op: 'M', points: [[x1, y1]]),
          PathCommand.new(op: 'L', points: [[x2, y2]])
        ]
        Path.new(id: id, rect: rect, path: path, style: stroke_style(data))
      end

      def build_image(box, id, page_height)
        Image.new(
          id: id,
          rect: rect_from_bottom(box.x, box.y, box.width, box.height, page_height),
          image: ImageRef.new(resource: box.data[:image_ref].to_s)
        )
      end

      def build_rotated_text(box, id, page_height)
        data = box.data
        style = data[:style]
        text = data[:text].to_s
        line_height = data[:line_height].to_f
        measurer = GlyphMeasurer.new(font_name: style.font_name)
        ascender = measurer.ascender(font_size: style.font_size)
        baseline_y = page_height - (box.y.to_f + line_height - ascender)
        size = style.font_size.to_f
        advances = text.each_char.map { |char| measurer.advance_width(char, font_size: size) }
        run = TextRun.new(
          id: "#{id}-r0", font: style.font_name.to_s, font_size: size, text: text,
          advances: advances, direction: 'ltr', orientation: 'rotated',
          style: style_from_definition(style)
        )
        line = Line.new(
          id: "#{id}-l0", baseline: Point.new(x: box.x.to_f, y: baseline_y),
          extent: Size.new(width: box.width.to_f, height: line_height),
          items: [run], align: 'left'
        )
        style_hash = (style_from_definition(style) || {}).merge('rotation' => data[:angle].to_f)
        TextBlock.new(
          id: id,
          rect: rect_from_bottom(box.x, box.y, box.width, box.height, page_height),
          lines: [line],
          style: style_hash
        )
      end

      def build_streams(psm_pages, annotations = [], anchors = [])
        streams = []
        fragments = []
        psm_pages.each_with_index do |page, index|
          body = page.regions.find { |region| region.name == 'body' }
          next unless body

          last = index == psm_pages.length - 1
          fragments << Fragment.new(
            id: "frag-#{page.number}", page: page.number, region: 'body',
            item_range: [0, body.items.length], break_kind: last ? 'none' : 'page'
          )
        end
        unless fragments.empty?
          streams << Stream.new(id: 'stream-body', flow: 'body', fragments: fragments)
        end

        footnote_fragments = build_footnote_fragments(psm_pages)
        unless footnote_fragments.empty?
          streams << Stream.new(id: 'stream-footnote', flow: 'footnote',
                                fragments: footnote_fragments)
        end

        annotation_fragments = build_annotation_fragments(psm_pages, annotations, anchors)
        unless annotation_fragments.empty?
          streams << Stream.new(id: 'stream-annotation', flow: 'annotation',
                                fragments: annotation_fragments)
        end
        streams
      end

      def build_annotation_fragments(psm_pages, annotations, anchors)
        anchor_boxes = anchors.to_h { |anchor| [anchor.id, anchor.box_id] }
        fragments = []
        annotations.each do |annotation|
          page, region, item_range = annotation_fragment_target(psm_pages, annotation,
                                                                anchor_boxes[annotation.anchor])
          next unless page

          slot = fragments.count { |fragment| fragment.page == page.number } + 1
          fragments << Fragment.new(
            id: "frag-annotation-#{page.number}-#{slot}", page: page.number,
            region: region.name, item_range: item_range, break_kind: 'none'
          )
        end
        fragments
      end

      def annotation_fragment_target(psm_pages, annotation, box_id)
        psm_pages.each do |page|
          page.regions.each do |region|
            index = region.items.index { |item| item.id == box_id }
            return [page, region, [index, index + 1]] if index
          end
        end
        page = psm_pages.find do |candidate|
          candidate.regions.any? { |region| rect_overlaps?(region.rect, annotation.rect) }
        end
        return [nil, nil, nil] unless page

        region = page.regions.find { |candidate| rect_overlaps?(candidate.rect, annotation.rect) }
        [page, region, [0, region.items.length]]
      end

      def rect_overlaps?(first, second)
        return false unless first && second

        first.x < second.x + second.width && second.x < first.x + first.width &&
          first.y < second.y + second.height && second.y < first.y + first.height
      end

      def build_footnote_fragments(psm_pages)
        pages = psm_pages.select do |page|
          page.regions.any? { |region| region.name == 'footnote' }
        end
        pages.each_with_index.map do |page, index|
          region = page.regions.find { |candidate| candidate.name == 'footnote' }
          Fragment.new(
            id: "frag-footnote-#{page.number}", page: page.number, region: 'footnote',
            item_range: [0, region.items.length],
            break_kind: index == pages.length - 1 ? 'none' : 'page'
          )
        end
      end

      def build_structure(psm_pages)
        children = psm_pages.flat_map do |page|
          page.regions.flat_map do |region|
            region.items.filter_map do |item|
              role = structure_role(item, region)
              next nil unless role

              StructNode.new(
                id: "struct-#{item.id}",
                role: role,
                namespace: 'SSN_2_0',
                children: [BoxRef.new(box_id: item.id)]
              )
            end
          end
        end
        StructNode.new(id: 'struct-root', role: 'Document', namespace: 'SSN_2_0',
                       children: children)
      end

      def structure_role(item, region)
        return 'Note' if region.name == 'footnote' && item.is_a?(TextBlock)

        case item
        when TextBlock then 'P'
        when Image then 'Figure'
        end
      end

      def rect_from_bottom(x, y_bottom, width, height, page_height)
        Rect.new(
          x: x.to_f,
          y: page_height - (y_bottom.to_f + height.to_f),
          width: width.to_f,
          height: height.to_f
        )
      end

      def align_name(align)
        name = align.to_s
        ALIGNMENTS.include?(name) ? name : nil
      end

      def stroke_style(data)
        style = {}
        style['stroke_color'] = data[:stroke_color].to_s if data[:stroke_color]
        style['fill_color'] = data[:fill_color].to_s if data[:fill_color]
        style['stroke_width'] = data[:stroke_width].to_f if data[:stroke_width]
        style.empty? ? nil : style
      end

      def style_from_definition(style)
        return nil unless style.is_a?(Style::Definition)

        result = {}
        result['font'] = style.font_name.to_s unless style.font_name.nil?
        result['size'] = style.font_size.to_f
        align = align_name(style.align)
        result['align'] = align if align
        result['color'] = style.fill_color if style.fill_color.is_a?(String)
        result['decoration'] = 'underline' if style.underline
        result.empty? ? nil : result
      end
    end
  end
end
