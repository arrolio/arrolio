# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Arrolio::FontMetrics::AfmMetrics do
  describe 'UNICODE_GLYPH_NAMES' do
    it 'is a deep-frozen shareable table every Ractor reads' do
      expect(Ractor.shareable?(described_class::UNICODE_GLYPH_NAMES)).to be(true)
    end

    it 'maps codepoints to PostScript glyph names' do
      expect(described_class::UNICODE_GLYPH_NAMES[233]).to eq('eacute')
      expect(described_class::UNICODE_GLYPH_NAMES[56]).to eq('eight')
      expect(described_class::UNICODE_GLYPH_NAMES[65]).to eq('A')
    end
  end

  describe '.for_name' do
    it 'measures non-ASCII text through glyph names' do
      metrics = described_class.for_name('Helvetica')

      expect(metrics.width_of_string('é', font_size: 12)).to be_positive
    end

    it 'returns nil for a font outside the standard 14' do
      expect(described_class.for_name('NotAStandardFont')).to be_nil
    end
  end
end
