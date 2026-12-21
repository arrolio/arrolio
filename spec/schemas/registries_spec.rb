# frozen_string_literal: true

require 'spec_helper'
require_relative '../../scripts/schema_validator'

RSpec.describe 'Arrolio schema registries' do
  describe 'diagnostic-codes.json' do
    registry = SchemaValidator.registry('diagnostic-codes.json')

    it 'publishes codes with a known stage and severity' do
      registry['codes'].each_value do |meta|
        expect(registry['stages']).to include(meta['stage'])
        expect(registry['severities']).to include(meta['severity'])
        expect(meta['summary']).to be_a(String)
      end
    end

    it 'matches the code pattern and the stage prefix' do
      prefixes = { 'frontend-fo' => 'FO', 'frontend-css' => 'CSS', 'frontend-idml' => 'IDML' }
      registry['codes'].each do |code, meta|
        expect(code).to match(Regexp.new(registry['code_pattern']))
        prefix = prefixes.fetch(meta['stage'], meta['stage'].upcase)
        expect(code).to start_with("ARO-#{prefix}-")
      end
    end

    it 'cross-links every code to a design document' do
      registry['codes'].each_value do |meta|
        expect(meta['docs']).to all(match(/\A[0-9]{2}-[a-z0-9-]+\.md\z/))
      end
    end

    it 'defines each code once' do
      expect(registry['codes'].keys.uniq.length).to eq(registry['codes'].length)
    end
  end

  describe 'annotation-kinds.json' do
    registry = SchemaValidator.registry('annotation-kinds.json')

    it 'pins the 20 built-in CHAM kinds' do
      expect(registry['kinds'].keys).to contain_exactly(
        'pron', 'pinyin', 'bpmf', 'jyutping', 'fanqie', 'zhiyin', 'tone',
        'meaning', 'person', 'place', 'event', 'date', 'allusion', 'commentary',
        'translation', 'collation', 'variant', 'skqs-variant', 'see-also', 'speaker'
      )
    end

    it 'gives every kind a display order, lane and param lists' do
      registry['kinds'].each_value do |kind|
        expect(kind['display_order']).to be_a(Integer)
        expect(kind['suggested_lane']).to be_a(String)
        expect(kind['required_params']).to be_an(Array)
        expect(kind['optional_params']).to be_an(Array)
      end
    end
  end

  it 'lets unknown annotation kinds round-trip (open registry hook)' do
    path = SchemaValidator.fixture_path('content', 'valid-minimal.json')
    document = JSON.parse(File.read(path))
    document['annotations'].first['kind'] = 'my-custom-kind'
    expect(SchemaValidator.valid?('content', document)).to be(true)
  end
end
