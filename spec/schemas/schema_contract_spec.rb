# frozen_string_literal: true

require 'spec_helper'
require_relative '../../scripts/schema_validator'

RSpec.describe 'Arrolio model schemas' do
  models = {
    'content' => 'arrolio.content',
    'layoutspec' => 'arrolio.layoutspec',
    'psm' => 'arrolio.psm',
    'pps' => 'arrolio.pps',
    'diagnostics' => 'arrolio.diagnostics'
  }

  models.each do |model, schema_id|
    describe "#{model}.schema.json" do
      Dir[SchemaValidator.fixture_path(model, 'valid-*.json')].each do |path|
        it "accepts #{File.basename(path)}" do
          document = JSON.parse(File.read(path))
          expect(SchemaValidator.errors(model, document)).to eq([])
        end
      end

      Dir[SchemaValidator.fixture_path(model, 'invalid-*.json')].each do |path|
        it "rejects #{File.basename(path)}" do
          document = JSON.parse(File.read(path))
          expect(SchemaValidator.valid?(model, document)).to be(false)
        end
      end

      it 'declares the 2020-12 meta-schema, $id and envelope consts' do
        schema = SchemaValidator.load_schema(model)
        expect(schema['$schema']).to eq('https://json-schema.org/draft/2020-12/schema')
        expect(schema['$id']).to end_with("/#{model}.schema.json")
        expect(schema['properties']['schema']).to eq('const' => schema_id)
        expect(schema['properties']['schema_version']).to eq('const' => '0.1.0')
      end
    end
  end

  describe 'LayoutSpec selector grammar' do
    def document_with_selector(selector)
      {
        'schema' => 'arrolio.layoutspec', 'schema_version' => '0.1.0',
        'page_masters' => {
          'body' => { 'size' => 'A4', 'margins' => 72,
                      'regions' => { 'body' => { 'name' => 'body' } } }
        },
        'rules' => [{ 'selector' => selector, 'style' => {} }]
      }
    end

    ['paragraph', 'heading:first', 'heading:left', 'heading:right', 'heading:nth(2)',
     'caption,note', 'table-cell:first'].each do |selector|
      it "accepts #{selector.inspect}" do
        expect(SchemaValidator.valid?('layoutspec', document_with_selector(selector))).to be(true)
      end
    end

    ['', 'paragraph:hover', ':first', 'para > span', 'a,,b'].each do |selector|
      it "rejects #{selector.inspect}" do
        expect(SchemaValidator.valid?('layoutspec', document_with_selector(selector))).to be(false)
      end
    end
  end

  it 'allows overlapping annotation ranges' do
    document = JSON.parse(File.read(SchemaValidator.fixture_path('content', 'valid-cham.json')))
    ranges = document['annotations'].filter_map do |annotation|
      annotation['target'] if annotation.dig('target', 'type') == 'char_range'
    end
    overlapping = ranges.combination(2).any? { |a, b| a['start'] < b['end'] && b['start'] < a['end'] }
    expect(overlapping).to be(true)
    expect(SchemaValidator.valid?('content', document)).to be(true)
  end
end
