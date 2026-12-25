# frozen_string_literal: true

require 'spec_helper'

# Fontist-backed resolution, opt-in: ARROLIO_FONTIST_SPEC=1 bundle exec rspec
# spec/arrolio/font/resolver_fontist_integration_spec.rb
#
# The default suite never loads fontist (that would make font resolution
# depend on the host's installed fonts); this file loads it on purpose to
# pin the two contracts that matter for Ractors: the main Ractor resolves
# installed fonts from disk, a worker resolves them from the state the
# application's boot phase published (Fontist.publish_ractor_state!), and a
# worker without that boot phase gets a RactorContractError instead of a
# silently empty lookup.
RSpec.describe 'Arrolio::Font::Resolver through Fontist',
               if: ENV.fetch('ARROLIO_FONTIST_SPEC', nil) && Arrolio::Parallel.parallel_available? do
  before(:each) do
    require 'fontist'
    Fontist::Global.reset!
  end

  let(:installed_family) do
    candidates = ['Arial', 'Times New Roman', 'Helvetica', 'Liberation Sans', 'DejaVu Sans']
    candidates.find { |name| Fontist::SystemFont.find(name)&.first }
  end

  it 'resolves an installed family to a font file on the main Ractor' do
    skip 'no probe font installed' unless installed_family

    path = Arrolio::Font::Resolver.new.resolve(installed_family)
    expect(path).to eq(Fontist::SystemFont.find(installed_family).first)
    expect(File.exist?(path)).to be(true)
  end

  it 'returns nil for an unknown family on the main Ractor' do
    expect(Arrolio::Font::Resolver.new.resolve('ArrolioNoSuchFont')).to be_nil
  end

  it 'surfaces the missing boot phase from a worker as a contract error' do
    message = ractor_value(Ractor.new do
      Arrolio::Font::Resolver.new.resolve('Arial')
      'no error'
    rescue Arrolio::RactorContractError => e
      e.message
    end)

    expect(message).to include('cannot run in a non-main Ractor')
      .and include('Fontist.publish_ractor_state!')
  end

  it 'resolves the same font file from a worker after the boot phase' do
    skip 'no probe font installed' unless installed_family

    Fontist.publish_ractor_state!
    worker_path = ractor_value(Ractor.new(installed_family) do |family|
      Arrolio::Font::Resolver.new.resolve(family)
    end)

    expect(worker_path).to eq(Fontist::SystemFont.find(installed_family).first)
  ensure
    Fontist::Global.reset!
  end

  it 'resolves inside a Parallel.map job after the boot phase' do
    skip 'no probe font installed' unless installed_family

    Fontist.publish_ractor_state!
    paths = Arrolio::Parallel.map([installed_family, installed_family], workers: 2) do |family|
      Arrolio::Font::Resolver.new.resolve(family)
    end

    expect(paths.uniq.size).to eq(1)
    expect(paths.first).to end_with('.ttf')
  ensure
    Fontist::Global.reset!
  end
end
