# frozen_string_literal: true

require 'spec_helper'
require File.expand_path('../../rakelib/gem_platform', __dir__)

RSpec.describe Arrolio::GemPlatform do
  def spec_for(platform)
    Gem::Specification.new do |spec|
      spec.name = 'arrolio-probe'
      spec.version = '0.0.1'
      spec.summary = 'probe'
      spec.authors = ['probe']
      spec.platform = Gem::Platform.new(platform)
    end
  end

  it 'stamps x86_64 linux as x86_64-linux-gnu' do
    spec = described_class.stamp(spec_for('x86_64-linux'))

    expect(spec.platform.to_s).to eq('x86_64-linux-gnu')
    expect(spec.platform.version).to eq('gnu')
  end

  it 'stamps aarch64 linux as aarch64-linux-gnu' do
    spec = described_class.stamp(spec_for('aarch64-linux'))

    expect(spec.platform.to_s).to eq('aarch64-linux-gnu')
  end

  it 'stamps arm linux as arm-linux-gnueabihf' do
    spec = described_class.stamp(spec_for('arm-linux'))

    expect(spec.platform.to_s).to eq('arm-linux-gnueabihf')
  end

  it 'leaves musl platforms untouched' do
    ['x86_64-linux-musl', 'aarch64-linux-musl', 'arm-linux-musl'].each do |platform|
      spec = spec_for(platform)
      described_class.stamp(spec)

      expect(spec.platform.to_s).to eq(platform)
    end
  end

  it 'leaves darwin and windows platforms untouched' do
    ['arm64-darwin', 'x86_64-darwin', 'x64-mingw-ucrt', 'aarch64-mingw-ucrt'].each do |platform|
      spec = spec_for(platform)
      described_class.stamp(spec)

      expect(spec.platform.to_s).to eq(platform)
    end
  end

  it 'synchronizes original_platform so RubyGems 3.4-3.5 metadata serializes the stamped platform' do
    {
      'x86_64-linux' => 'x86_64-linux-gnu',
      'aarch64-linux' => 'aarch64-linux-gnu',
      'arm-linux' => 'arm-linux-gnueabihf'
    }.each do |legacy, gnu|
      spec = described_class.stamp(spec_for(legacy))

      expect(spec.original_platform.to_s).to eq(gnu)
    end
  end

  it 'applies the RubyGems 3.3.22 floor to stamped gems' do
    spec = described_class.stamp(spec_for('x86_64-linux'))

    expect(spec.required_rubygems_version).to eq(Gem::Requirement.new('>= 3.3.22'))
  end

  it 'does not make a stamped gnu platform match a musl runtime' do
    gnu = described_class.stamp(spec_for('x86_64-linux')).platform
    glibc_runtime = Gem::Platform.new('x86_64-linux')
    musl_runtime = Gem::Platform.new('x86_64-linux-musl')

    expect(gnu =~ glibc_runtime).to be(true)
    expect(gnu =~ musl_runtime).to be(false)
    # The legacy versionless linux platform is the ambiguity being fixed.
    expect(Gem::Platform.new('x86_64-linux') =~ musl_runtime).to be(true)
  end
end
