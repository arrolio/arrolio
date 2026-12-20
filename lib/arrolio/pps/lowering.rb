# frozen_string_literal: true

module Arrolio
  module Pps
    # Pure lowering of PSM pages to Page Presentation Streams:
    # no measurement, no line breaking, no layout decisions.
    module Lowering
      module_function

      # Lowers every page of a PSM LayoutDocument to a PPS PagePresentation.
      def lower_document(document)
        context = build_context(document)
        pages = document.pages.map { |page| lower_page(page, context) }
        resources = Resources.new(fonts: context[:fonts], images: context[:images],
                                  colours: nil)
        pages.map do |presentation|
          PagePresentation.new(page: presentation.page, ops: presentation.ops,
                               resources: resources)
        end
      end

      def lower_page(page, context)
        ops = []
        mcid = 0
        page.regions.each do |region|
          region.items.each do |item|
            mcid = lower_box(item, ops, context, mcid)
          end
        end
        PagePresentation.new(
          page: PageRef.new(number: page.number, page_master: page.page_master),
          ops: ops, resources: nil
        )
      end

      def lower_box(box, ops, context, mcid)
        case box
        when Psm::TextBlock then lower_text_block(box, ops, context, mcid)
        when Psm::Image then lower_image(box, ops, context, mcid)
        when Psm::Path
          lower_path(box, ops)
          mcid
        when Psm::Group
          box.children.reduce(mcid) { |m, child| lower_box(child, ops, context, m) }
        else
          mcid
        end
      end

      def lower_text_block(block, ops, context, mcid)
        struct_id = context[:struct_ids][block.id]
        ops << BeginMarkedContentOp.new(tag: 'P', mcid: mcid, struct_id: struct_id) if struct_id
        block_anchors = context[:anchors][block.id]
        char_offset = 0
        block.lines.each do |line|
          line.items.each do |run|
            next unless run.is_a?(Psm::TextRun)

            length = run_length(run)
            range = [char_offset, char_offset + length]
            anchors = run_anchors(block_anchors, range)
            ops << GlyphTextOp.new(run: glyph_run(run, line, context, anchors))
            char_offset += length
          end
        end
        ops << EndMarkedContentOp.new if struct_id
        struct_id ? mcid + 1 : mcid
      end

      def lower_image(image, ops, context, mcid)
        struct_id = context[:struct_ids][image.id]
        ops << BeginMarkedContentOp.new(tag: 'Figure', mcid: mcid, struct_id: struct_id) if struct_id
        image_id = context[:images_by_ref][image.image.resource]
        ops << DrawOp.new(body: ImageDraw.new(image: image_id, rect: image.rect))
        ops << EndMarkedContentOp.new if struct_id
        struct_id ? mcid + 1 : mcid
      end

      def lower_path(path, ops)
        ops << DrawOp.new(body: PathDraw.new(path: path.path, style: path.style))
      end

      def glyph_run(run, line, context, anchors)
        baseline = line.baseline
        offsets = run.offsets
        if offsets && !offsets.empty?
          first = offsets.first
          uniform = offsets.all? { |point| point.x == first.x && point.y == first.y }
          if uniform && (!first.x.zero? || !first.y.zero?)
            baseline = Psm::Point.new(x: baseline.x + first.x, y: baseline.y + first.y)
            offsets = nil
          end
        end
        GlyphRun.new(
          font: context[:fonts_by_name][run.font],
          id: run.id,
          anchors: anchors,
          glyphs: run.glyphs,
          text: run.text,
          advances: run.advances,
          offsets: offsets,
          direction: run.direction,
          orientation: run.orientation,
          baseline: baseline,
          font_size: run.font_size,
          style: run.style
        )
      end

      def run_length(run)
        return run.text.length if run.text && !run.text.empty?

        run.glyphs ? run.glyphs.length : 0
      end

      def run_anchors(block_anchors, range)
        return nil unless block_anchors

        anchors = block_anchors.filter_map do |id, glyph_range|
          next id if glyph_range.nil?

          start_offset, end_offset = glyph_range
          id if start_offset < range[1] && range[0] < end_offset
        end
        anchors.empty? ? nil : anchors
      end

      def build_context(document)
        context = {
          fonts: {}, images: {},
          fonts_by_name: {}, images_by_ref: {},
          struct_ids: index_structure(document.structure),
          anchors: index_anchors(document.anchors)
        }
        document.pages.each do |page|
          page.regions.each do |region|
            region.items.each { |item| index_item(item, context) }
          end
        end
        context
      end

      def index_item(item, context)
        case item
        when Psm::TextBlock
          item.lines.each do |line|
            line.items.each { |run| register_font(run.font, context) }
          end
        when Psm::Image
          register_image(item.image.resource, context)
        when Psm::Group
          item.children.each { |child| index_item(child, context) }
        end
      end

      def register_font(name, context)
        return if context[:fonts_by_name].key?(name)

        id = "F#{context[:fonts_by_name].length + 1}"
        context[:fonts_by_name][name] = id
        context[:fonts][id] = FontResource.new(name: name)
      end

      def register_image(resource, context)
        return if context[:images_by_ref].key?(resource)

        id = "I#{context[:images_by_ref].length + 1}"
        context[:images_by_ref][resource] = id
        context[:images][id] = ImageResource.new(format: image_format(resource),
                                                 image_ref: resource)
      end

      def image_format(resource)
        case resource.to_s.downcase
        when /\.jpe?g\z/ then 'jpeg'
        when /\.jp2\z/ then 'jpeg2000'
        when /\.svg\z/ then 'svg'
        else 'png'
        end
      end

      def index_anchors(anchors)
        map = {}
        Array(anchors).each do |anchor|
          id = anchor.id || "anchor-#{anchor.box_id}"
          (map[anchor.box_id] ||= []) << [id, anchor.glyph_range]
        end
        map
      end

      def index_structure(node)
        map = {}
        if node.id.to_s.start_with?('struct-') && node.children.length == 1
          child = node.children.first
          map[child.box_id] = node.id if child.is_a?(Psm::BoxRef)
        end
        node.children.each do |child|
          map.merge!(index_structure(child)) if child.is_a?(Psm::StructNode)
        end
        map
      end
    end
  end
end
