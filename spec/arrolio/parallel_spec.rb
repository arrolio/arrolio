# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Arrolio::Parallel do
  describe '.parallel_available?' do
    it 'is true on CRuby with Ractor outside Windows and Ruby 3.3, and exposes a processor-sized default' do
      expected = RUBY_ENGINE == 'ruby' && !RUBY_VERSION.start_with?('3.3.') &&
                 !Gem::Platform.local.os.match?(/mingw|mswin|windows/)

      expect(described_class.parallel_available?).to eq(expected)
      expect(described_class.default_workers).to be_positive
    end
  end

  describe '.map' do
    it 'returns the results in input order whatever the completion order', :parallel do
      items = [3, 1, 2, 5, 4, 6]
      results = described_class.map(items, workers: 3) do |x|
        sleep(0.01 * (x % 3))
        x * 10
      end

      expect(results).to eq(items.map { |x| x * 10 })
    end

    it 'runs sequentially with workers: 1 and returns the same results' do
      expect(described_class.map([1, 2, 3], workers: 1) { |x| x + 1 }).to eq([2, 3, 4])
    end

    it 'gives every job its own Context', :parallel do
      described_class.map([1, 2, 3]) { Arrolio::Logger.level = :debug }

      expect(Arrolio::Logger.level_name).to eq(:warn)
    end

    it 'propagates the job exception itself when running sequentially' do
      expect do
        described_class.map([:ok, :bad], workers: 1) do |item|
          raise ArgumentError, 'bad job' if item == :bad

          item
        end
      end.to raise_error(ArgumentError, 'bad job')
    end

    it 'fails the whole call with WorkerError carrying the job index and the worker exception', :parallel do
      error = begin
        described_class.map([:ok, :bad, :ok], workers: 2) do |item|
          raise ArgumentError, 'bad job' if item == :bad

          item
        end
      rescue described_class::WorkerError => e
        e
      end

      expect(error.index).to eq(1)
      expect(error.cause).to be_a(ArgumentError)
      expect(error.message).to include('parallel job 1 failed').and include('bad job')
    end

    it 'requires a job block' do
      expect { described_class.map([1]) }.to raise_error(ArgumentError, /job block/)
    end

    it 'lets Ruby reject a job block that captures an unshareable outer variable', :parallel do
      outer = +'mutable'
      # Ruby 3.2-4.0 reject any outer capture with ArgumentError; Ruby 4.1+
      # shares shareable captures and rejects unshareable ones.
      rejected = RUBY_VERSION.start_with?('4.1') ? Ractor::IsolationError : ArgumentError

      expect { described_class.map([1, 2]) { |x| x + outer.size } }.to raise_error(rejected)
    end
  end

  describe '.render' do
    let(:fixtures) { File.expand_path('../../.github/scripts/fixtures', __dir__) }
    let(:xml) { File.read(File.join(fixtures, 'sample.xml')) }
    let(:flavor) { Arrolio::Native::Flavor.load(fixtures, name: 'sample') }

    it 'renders every document to PDF bytes in input order', :native do
      pdfs = described_class.render_pdfs([xml, xml, xml], flavor, workers: 2)

      expect(pdfs.size).to eq(3)
      expect(pdfs.map { |pdf| pdf.byteslice(0, 5) }.uniq).to eq(['%PDF-'])
      expect(pdfs.map(&:bytesize).uniq.size).to eq(1)
    end

    it 'lays every document out to the canonical PSM JSON', :native do
      layouts = described_class.layout_jsons([xml, xml], flavor, workers: 2)

      expect(layouts.size).to eq(2)
      expect(layouts).to all(include('"schema": "arrolio.psm"'))
    end

    it 'renders HTML for every document', :native do
      pages = described_class.render([xml], flavor, method: :render_html, workers: 1)

      expect(pages.first).to include('<html')
    end

    it 'surfaces a failing document as WorkerError with its index and the engine error', :native, :parallel do
      error = begin
        described_class.render_pdfs([xml, '<not-xml', xml], flavor, workers: 3)
      rescue described_class::WorkerError => e
        e
      end

      expect(error.index).to eq(1)
      expect(error.cause).to be_a(RuntimeError)
      expect(error.message).to include('could not parse XML')
    end

    it 'rejects an unknown render method' do
      expect { described_class.render([xml], flavor, method: :nope) }
        .to raise_error(ArgumentError, /unknown native render method :nope/)
    end
  end
end
