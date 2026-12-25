# frozen_string_literal: true

module Arrolio
  module FontMetrics
    # Glyph-width lookup against the AFM data shipped for the 14 PDF
    # PDF standard Type1 fonts.
    class AfmMetrics
      UNITS_PER_EM = 1000

      # Unicode codepoint → PostScript glyph name, parsed once at load time
      # from the gem's Adobe Glyph List copy. GLOBAL READ-ONLY content: the
      # table is deep-frozen, so every Ractor reads the same shareable
      # snapshot. (Eikogram::Pdf::Font::GlyphList fills module state on first use,
      # which neither loads nor reads in a non-main Ractor.)
      UNICODE_GLYPH_NAMES = begin
        table = {}
        File.foreach(DataDir.glyphlist, encoding: 'UTF-8') do |line|
          next if line.start_with?('#')

          name, value = line.split(';', 2)
          next if value.nil? || value.strip.empty?

          table[value.strip.ord] ||= name.strip
        end
        (0x21..0x7E).each { |codepoint| table[codepoint] ||= codepoint.chr }
        Ractor.make_shareable(table)
      end

      attr_reader :font_name, :afm

      def initialize(font_name, afm)
        @font_name = font_name.to_s
        @afm = afm
      end

      def self.for_name(name)
        afm = Eikogram::Pdf::Font::Type1::FontMetrics.for_standard_font(name.to_s)
        return nil unless afm

        new(name, afm)
      end

      def units_per_em
        UNITS_PER_EM
      end

      def advance_width(char)
        metric = metric_for(char)
        metric ? metric[:width] : 0
      end

      def width_of_string(str, font_size:)
        scale = font_size.to_f / units_per_em
        str.each_char.sum { |c| advance_width(c) * scale }
      end

      def ascender(font_size: 12)
        (afm.ascender || 800) * font_size.to_f / units_per_em
      end

      def descender(font_size: 12)
        (afm.descender || -200) * font_size.to_f / units_per_em
      end

      def cap_height(font_size: 12)
        (afm.cap_height || 700) * font_size.to_f / units_per_em
      end

      def line_height(font_size:, line_spacing: 1.2)
        ((afm.ascender || 800).to_f - (afm.descender || -200).to_f) *
          font_size.to_f / units_per_em * line_spacing.to_f
      end

      private

      def metric_for(char)
        codepoint = char.ord
        if codepoint < 0x80
          m = afm.metrics.char_metrics[codepoint]
          return m if m
        end

        name = glyph_name_for(char)
        afm.metrics.char_metrics[name] if name
      end

      def glyph_name_for(char)
        UNICODE_GLYPH_NAMES[char.ord]
      end
    end
  end
end
