# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Arrolio::Harness::LayoutJsonDiff do
  describe '.canonical_json' do
    it 'sorts keys recursively so serialization is deterministic' do
      first = described_class.canonical_json({ 'b' => 1, 'a' => { 'd' => 2, 'c' => 3 } })
      second = described_class.canonical_json({ 'a' => { 'c' => 3, 'd' => 2 }, 'b' => 1 })
      expect(first).to eq(second)
      expect(first.index('"a"')).to be < first.index('"b"')
    end

    it 'round-trips a PSM document through JSON without loss' do
      path = File.expand_path('../../../schemas/fixtures/psm/valid-minimal.json', __dir__)
      document = JSON.parse(File.read(path))
      canonical = described_class.canonical_json(document)
      expect(JSON.parse(canonical)).to eq(document)
      expect(described_class.canonical_json(JSON.parse(canonical))).to eq(canonical)
    end
  end

  describe '.diff' do
    it 'reports identical documents as equal' do
      document = { 'schema' => 'arrolio.psm', 'pages' => [{ 'number' => 1 }] }
      result = described_class.diff(document, document)
      expect(result[:equal]).to be(true)
      expect(result[:differences]).to eq([])
    end

    it 'reports a changed nested value by JSON pointer path' do
      expected = { 'pages' => [{ 'media_box' => { 'width' => 595.28 } }] }
      actual = { 'pages' => [{ 'media_box' => { 'width' => 600.0 } }] }
      result = described_class.diff(expected, actual)
      difference = result[:differences].first
      expect(result[:equal]).to be(false)
      expect(difference.path).to eq('/pages/0/media_box/width')
      expect(difference.kind).to eq('changed')
      expect(difference.expected).to eq(595.28)
      expect(difference.actual).to eq(600.0)
    end

    it 'reports missing and unexpected keys' do
      result = described_class.diff({ 'a' => 1, 'only_expected' => 2 },
                                    { 'a' => 1, 'only_actual' => 3 })
      kinds = result[:differences].map { |d| [d.path, d.kind] }
      expect(kinds).to contain_exactly(['/only_actual', 'unexpected'], ['/only_expected', 'missing'])
    end

    it 'reports array length differences' do
      result = described_class.diff({ 'pages' => [1, 2] }, { 'pages' => [1] })
      expect(result[:differences].map(&:kind)).to eq(['missing'])
      expect(result[:differences].first.path).to eq('/pages/1')
    end

    it 'formats a difference with its path and values' do
      difference = described_class.diff({ 'a' => 1 }, { 'a' => 2 })[:differences].first
      expect(difference.to_s).to include('/a changed: expected=1 actual=2')
    end
  end
end
