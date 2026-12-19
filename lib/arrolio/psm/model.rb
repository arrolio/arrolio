# frozen_string_literal: true

module Arrolio
  module Psm
    # Canonical geometry: points (1/72 in), origin top-left, x right, y down.
    Point = Struct.new(:x, :y, keyword_init: true)
    Size = Struct.new(:width, :height, keyword_init: true)
    Rect = Struct.new(:x, :y, :width, :height, keyword_init: true)
    ImageRef = Struct.new(:resource, :alt, :width, :height, keyword_init: true)
    DocumentInfo = Struct.new(:id, :title, :lang, :direction, keyword_init: true)
    CharacterGrid = Struct.new(:char_pitch, :line_pitch, :chars_per_line, :lines_per_page,
                               keyword_init: true)

    RunDecoration = Struct.new(:kind, :side, :style, keyword_init: true)
    TextRun = Struct.new(:id, :font, :font_size, :text, :glyphs, :advances, :offsets,
                         :direction, :orientation, :style, :decorations, keyword_init: true)
    Line = Struct.new(:id, :baseline, :extent, :items, :align, keyword_init: true)
    TextBlock = Struct.new(:id, :role, :rect, :lines, :style, :character_grid, keyword_init: true)
    Image = Struct.new(:id, :role, :rect, :image, :style, keyword_init: true)
    PathCommand = Struct.new(:op, :points, keyword_init: true)
    Path = Struct.new(:id, :role, :rect, :path, :style, keyword_init: true)
    Group = Struct.new(:id, :role, :rect, :children, :style, keyword_init: true)

    Region = Struct.new(:name, :rect, :items, keyword_init: true)
    Page = Struct.new(:id, :number, :page_master, :media_box, :crop_box, :bleed_box,
                      :rotation, :regions, :character_grid, keyword_init: true)
    Fragment = Struct.new(:id, :page, :region, :item_range, :break_kind, keyword_init: true)
    Stream = Struct.new(:id, :flow, :source, :fragments, keyword_init: true)
    BoxRef = Struct.new(:box_id, keyword_init: true)
    StructNode = Struct.new(:id, :role, :namespace, :children, :alt, :actual_text, :lang,
                            keyword_init: true)
    AnchorSource = Struct.new(:node, :offset_range, keyword_init: true)
    Anchor = Struct.new(:id, :source, :page, :box_id, :glyph_range, :kind, keyword_init: true)
    PlacedAnnotation = Struct.new(:annotation, :kind, :layer, :anchor, :base_range, :lane,
                                  :rect, :orientation, :continuation, keyword_init: true)
    Diagnostic = Struct.new(:code, :severity, :message, :source, keyword_init: true)

    LayoutDocument = Struct.new(:document, :pages, :streams, :anchors, :structure,
                                :annotations, :diagnostics, keyword_init: true)
  end
end
