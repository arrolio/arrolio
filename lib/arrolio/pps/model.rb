# frozen_string_literal: true

module Arrolio
  module Pps
    PagePresentation = Struct.new(:page, :ops, :resources, keyword_init: true)
    PageRef = Struct.new(:number, :page_master, keyword_init: true)
    Resources = Struct.new(:fonts, :images, :colours, keyword_init: true)
    FontResource = Struct.new(:name, :program, :cid, :widths, :to_unicode, :subset, :embedded,
                              keyword_init: true)
    ImageResource = Struct.new(:format, :image_ref, :width, :height, keyword_init: true)

    ShapeDraw = Struct.new(:shape, :rect, :style, keyword_init: true)
    PathDraw = Struct.new(:path, :style, keyword_init: true)
    ImageDraw = Struct.new(:image, :rect, keyword_init: true)

    GlyphRun = Struct.new(:font, :id, :anchors, :glyphs, :text, :advances, :offsets, :direction,
                          :orientation, :baseline, :font_size, :style, keyword_init: true)

    DrawOp = Struct.new(:body, keyword_init: true)
    GlyphTextOp = Struct.new(:run, keyword_init: true)
    BeginMarkedContentOp = Struct.new(:tag, :mcid, :struct_id, keyword_init: true)
    EndMarkedContentOp = Struct.new
    BeginAnnotationOp = Struct.new(:kind, :annotation_id, :rect, :struct_parent, :target,
                                   keyword_init: true)
    EndAnnotationOp = Struct.new(:annotation_id, keyword_init: true)
  end
end
