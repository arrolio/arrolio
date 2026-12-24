# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Arrolio::Global do
  after { described_class.reset! }

  describe '.register and []' do
    it 'registers deep-frozen shareable content' do
      value = { 'codes' => { 'A' => 'alpha' } }
      described_class.register(:probe, value)

      expect(described_class[:probe]).to eq(value)
      expect(described_class.entries).to be_frozen
      expect(Ractor.shareable?(described_class.entries)).to be(true)
    end

    it 'rebinds to a new frozen snapshot on every registration' do
      described_class.register(:a, 1)
      first = described_class.entries
      described_class.register(:b, 2)

      expect(first).to be_frozen
      expect(first).not_to equal(described_class.entries)
      expect(described_class.names).to include(:a, :b)
    end
  end

  describe '.load' do
    it 'lazily registers the block value on the main Ractor and then returns the snapshot' do
      value = described_class.load(:lazy_probe) { { 'codes' => ['a', 'b'] } }

      expect(value).to eq('codes' => ['a', 'b'])
      expect(described_class.load(:lazy_probe)).to equal(described_class[:lazy_probe])
      expect(Ractor.shareable?(described_class[:lazy_probe])).to be(true)
      expect(described_class.load(:lazy_probe) { raise 'block must not run twice' }).to eq(value)
    end
  end

  describe '.key? and .names' do
    it 'reflect registrations' do
      described_class.register(:x, 'x')

      expect(described_class).to be_key(:x)
      expect(described_class).not_to be_key(:y)
      expect(described_class.names).to include(:x)
    end
  end

  describe 'Ractor usage' do
    before { Arrolio::Context.warm! }

    it 'shares registered content with Ractors' do
      described_class.register(:shared_probe, 'shared')
      value = ractor_value(Ractor.new do
        Arrolio::Global[:shared_probe] # rubocop:disable RSpec/DescribedClass
      end)

      expect(value).to eq('shared')
    end
  end
end
