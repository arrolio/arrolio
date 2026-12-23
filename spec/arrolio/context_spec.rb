# frozen_string_literal: true

require 'spec_helper'

# Ruby 4.0 replaced Ractor#take with Ractor#value.
def ractor_value(ractor)
  if Ractor.method_defined?(:value)
    ractor.value
  else
    ractor.take
  end
end

RSpec.describe Arrolio::Context do
  describe '.current' do
    it 'returns the same Context within one Ractor' do
      expect(described_class.current).to equal(described_class.current)
    end

    it 'owns its font caches per Ractor' do
      described_class.isolated do
        Arrolio::FontMetrics::Registry.register_ttf('ContextProbe', '/nonexistent.ttf')
        in_main = Arrolio::FontMetrics::Registry.ttf_paths.key?('ContextProbe')
        in_ractor = ractor_value(Ractor.new do
          Arrolio::FontMetrics::Registry.ttf_paths.key?('ContextProbe')
        end)

        expect(in_main).to be(true)
        expect(in_ractor).to be(false)
      end
    end

    it 'keeps logger settings per Ractor' do
      described_class.isolated do
        Arrolio::Logger.level = :debug
        in_main = Arrolio::Logger.level_name
        in_ractor = ractor_value(Ractor.new { Arrolio::Logger.level_name })

        expect(in_main).to eq(:debug)
        expect(in_ractor).to eq(:warn)
      end
    end

    it 'loads diagnostics per Ractor' do
      known = ractor_value(Ractor.new { Arrolio::Diagnostics.known?('ARO-ENGINE-003') })
      expect(known).to be(true)
    end
  end

  describe '.use' do
    it 'installs the Context for the block and restores the previous one' do
      outer = described_class.current
      inner = described_class.new

      described_class.use(inner) do |context|
        expect(context).to equal(inner)
        expect(described_class.current).to equal(inner)
      end

      expect(described_class.current).to equal(outer)
    end

    it 'restores the previous Context when the block raises' do
      outer = described_class.current

      expect do
        described_class.use(described_class.new) { raise 'boom' }
      end.to raise_error(RuntimeError, 'boom')

      expect(described_class.current).to equal(outer)
    end
  end

  describe '.warm!' do
    it 'resolves the gem autoload tree on the current Ractor' do
      described_class.warm!

      pending_autoloads = Arrolio.constants(false).select { |name| Arrolio.autoload?(name) }
      expect(pending_autoloads).to be_empty
      expect(Arrolio::FontMetrics.autoload?(:AfmMetrics)).to be_nil
      expect(Arrolio::Native.autoload?(:Flavor)).to be_nil
    end
  end

  describe 'Ractor usage' do
    before { described_class.warm! }

    it 'measures text inside a Ractor' do
      width = ractor_value(Ractor.new do
        Arrolio::GlyphMeasurer.new(font_name: 'Helvetica').width_of_string('Hello', font_size: 12)
      end)

      expect(width).to be_positive
    end

    it 'reads the frozen flavor registry from a Ractor' do
      pipeline = Class.new do
        def self.render(_xml, io:, **_opts); end
      end
      Arrolio::Flavor::Registry.register(:context_probe, pipeline)
      expect(Arrolio::Flavor::Registry.flavors).to be_frozen

      registered = ractor_value(Ractor.new { Arrolio::Flavor::Registry.registered?(:context_probe) })
      expect(registered).to be(true)
    ensure
      Arrolio::Flavor::Registry.reset!
    end

    it 'calls the native extension from a Ractor' do
      skip 'native extension unavailable' unless Arrolio::Native.available?

      version = ractor_value(Ractor.new { Arrolio::Native.version })
      expect(version).to eq(Arrolio::Native.version)
    end
  end
end
