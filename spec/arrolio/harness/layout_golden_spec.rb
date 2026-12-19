# frozen_string_literal: true

require 'spec_helper'
require 'json'
require_relative '../../../scripts/layout_golden'

RSpec.describe 'layout.json golden suite' do
  let(:golden_path) { LayoutGolden::GOLDEN_PATH }
  let(:pps_path) { LayoutGolden::PPS_PATH }
  let(:golden) { JSON.parse(File.read(golden_path)) }
  let(:pps) { JSON.parse(File.read(pps_path)) }
  let(:layout) { LayoutGolden.document }
  let(:emitted) { LayoutGolden.psm_hash(layout) }
  let(:emitted_pps) { LayoutGolden.pps_hash(layout) }

  it 'commits a schema-valid PSM golden document' do
    expect(golden['schema']).to eq('arrolio.psm')
    expect(SchemaValidator.errors('psm', golden)).to eq([])
    expect(golden['pages'].length).to be >= 2
  end

  it 're-emits the golden from the same source with zero differences' do
    result = Arrolio::Harness::LayoutJsonDiff.diff(golden, emitted)

    expect(result[:differences]).to eq([])
    expect(result[:equal]).to be(true)
  end

  it 'matches the committed golden bytes exactly after canonicalization' do
    canonical = Arrolio::Harness::LayoutJsonDiff.canonical_json(emitted)

    expect(canonical).to eq(File.read(golden_path))
  end

  it 'commits a schema-valid first-page PPS golden matching the lowered page' do
    result = Arrolio::Harness::LayoutJsonDiff.diff(pps, emitted_pps)
    canonical = Arrolio::Harness::LayoutJsonDiff.canonical_json(emitted_pps)

    expect(SchemaValidator.errors('pps', pps)).to eq([])
    expect(pps['page']['number']).to eq(1)
    expect(result[:equal]).to be(true)
    expect(canonical).to eq(File.read(pps_path))
  end
end
