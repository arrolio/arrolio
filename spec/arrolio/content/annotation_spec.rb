# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Arrolio::Content::Annotation do
  def build(**overrides)
    options = { id: 'ann-1', target: { node: 'p-1', offset_range: [0, 2] },
                kind: 'pron', params: { 'lang' => 'zh' }, layer: 'layer-1' }
    described_class.new(**options, **overrides)
  end

  it 'builds an immutable annotation carrying the open kind and target' do
    annotation = build

    expect(annotation.id).to eq('ann-1')
    expect(annotation.kind).to eq('pron')
    expect(annotation.target).to eq(node: 'p-1', offset_range: [0, 2])
    expect(annotation.layer).to eq('layer-1')
    expect(annotation).to be_frozen
  end

  it 'round-trips unknown annotation kinds unchanged' do
    annotation = build(kind: 'custom-scholar-kind')

    expect(annotation.kind).to eq('custom-scholar-kind')
  end

  it 'compares by value' do
    first = build
    second = build

    expect(first).to eq(second)
    expect(first.hash).to eq(second.hash)
    expect(first).not_to eq(build(kind: 'commentary'))
  end

  it 'rejects a missing id, target or kind' do
    expect { build(id: '') }.to raise_error(Arrolio::ContentError)
    expect { build(target: nil) }.to raise_error(Arrolio::ContentError)
    expect { build(target: 42) }.to raise_error(Arrolio::ContentError)
    expect { build(kind: '') }.to raise_error(Arrolio::ContentError)
  end

  it 'is carried by Content::Document and validated there' do
    annotation = build
    document = Arrolio::Content::Document.new(annotations: [annotation])

    expect(document.annotations).to eq([annotation])
    expect { Arrolio::Content::Document.new(annotations: ['not-an-annotation']) }
      .to raise_error(Arrolio::ContentError)
  end
end
