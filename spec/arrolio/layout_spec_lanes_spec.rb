# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'Arrolio::LayoutSpec annotation lanes and layers' do
  let(:yaml) do
    <<~YAML
      default_page_template: body
      page_templates:
        body:
          page_size: A4
      styles:
        body:
          font_name: Times-Roman
      annotation_lanes:
        pron:
          lane: over
          size_ratio: 0.5
          gap: 1mm
          orientation: upright
          collision: stack
          allow_break: false
        commentary:
          lane: annotation
          collision: shift
      layers:
        - id: layer-guoju
          name: 郭璞注
          default: true
        - id: layer-wangbi
          name: 王弼注
          conditions: [commentary]
    YAML
  end

  let(:spec) { Arrolio::LayoutSpec::Loader.load(yaml) }

  it 'loads annotation lanes as typed LaneSpec values' do
    lane = spec.lane_for('pron')

    expect(lane).to be_a(Arrolio::LayoutSpec::LaneSpec)
    expect(lane.lane).to eq(:over)
    expect(lane.size_ratio).to eq(0.5)
    expect(lane.gap).to be_within(0.01).of(2.8346)
    expect(lane.orientation).to eq(:upright)
    expect(lane.collision).to eq(:stack)
    expect(lane.allow_break).to be(false)
  end

  it 'keys lanes by annotation kind and returns nil for unknown kinds' do
    expect(spec.lane_for('commentary').lane).to eq(:annotation)
    expect(spec.lane_for('unknown')).to be_nil
  end

  it 'loads layers as typed Layer values' do
    expect(spec.layers.map(&:id)).to eq(['layer-guoju', 'layer-wangbi'])
    expect(spec.layers.first.name).to eq('郭璞注')
    expect(spec.layers.first.default).to be(true)
    expect(spec.layers.last.conditions).to eq(['commentary'])
  end

  it 'defaults annotation_lanes and layers to empty collections' do
    minimal = Arrolio::LayoutSpec::Loader.load(<<~YAML)
      default_page_template: body
      page_templates:
        body: { page_size: A4 }
      styles:
        body: { font_name: Times-Roman }
    YAML

    expect(minimal.annotation_lanes).to eq({})
    expect(minimal.layers).to eq([])
  end
end
