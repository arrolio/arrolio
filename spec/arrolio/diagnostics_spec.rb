# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Arrolio::Diagnostics do
  describe '.known?' do
    it 'knows a registered code' do
      expect(described_class.known?('ARO-ENGINE-003')).to be(true)
    end

    it 'does not know an unregistered code' do
      expect(described_class.known?('ARO-NOPE-999')).to be(false)
    end
  end

  describe '.fetch' do
    it 'returns the registry entry' do
      entry = described_class.fetch('ARO-FO-001')
      expect(entry['severity']).to eq('warning')
      expect(entry['stage']).to eq('frontend-fo')
      expect(entry['summary']).to include('XSL-FO')
    end

    it 'raises UnknownCode for an unregistered code' do
      expect { described_class.fetch('ARO-NOPE-999') }
        .to raise_error(Arrolio::Diagnostics::UnknownCode)
    end
  end

  it 'reads every code from the shared registry file' do
    expect(described_class.codes.length).to be >= 20
  end
end
