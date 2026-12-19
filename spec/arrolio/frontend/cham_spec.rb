# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Arrolio::Frontend::Cham do
  let(:text) do
    <<~CHAM
      ## 注釋
      {1} pron type=hom lang=cmn [xíng][行]
      {2} meaning [行走]
      @title commentary [piece title note]
      @verse:1:0-2 collation source=skqs [variant][note]
      {3x} meaning [x]
      {4} meaning
      @contributor: A010
      @role: annotator
    CHAM
  end

  let(:parsed) { described_class.parse_annotations(text) }

  it 'parses marker-target entries into annotations with params and brackets' do
    annotation = parsed.annotations.first

    expect(annotation).to be_a(Arrolio::Content::Annotation)
    expect(annotation.target).to eq('{1}')
    expect(annotation.kind).to eq('pron')
    expect(annotation.params).to eq('type' => 'hom', 'lang' => 'cmn')
    expect(annotation.headword).to eq('xíng')
    expect(annotation.value).to eq('行')
    expect(annotation.id).to eq('cham-2')
  end

  it 'parses single-bracket values and named targets' do
    annotations = parsed.annotations

    expect(annotations.length).to eq(4)
    expect(annotations[1].target).to eq('{2}')
    expect(annotations[1].headword).to be_nil
    expect(annotations[1].value).to eq('行走')
    expect(annotations[2].target).to eq('@title')
    expect(annotations[2].kind).to eq('commentary')
  end

  it 'parses verse-range targets with two brackets' do
    annotation = parsed.annotations[3]

    expect(annotation.target).to eq('@verse:1:0-2')
    expect(annotation.headword).to eq('variant')
    expect(annotation.value).to eq('note')
  end

  it 'skips section directives and emits diagnostics for malformed lines' do
    expect(parsed.diagnostics.map(&:code)).to eq(['ARO-CONTENT-001', 'ARO-CONTENT-001'])
    expect(parsed.diagnostics.first.message).to include('{3x}')
    expect(parsed.diagnostics.last.message).to include('missing [value] bracket')
  end

  it 'is deterministic across parses' do
    second = described_class.parse_annotations(text)

    expect(second.annotations).to eq(parsed.annotations)
    expect(second.diagnostics.map(&:code)).to eq(parsed.diagnostics.map(&:code))
  end

  describe '.parse_inline_markers' do
    it 'strips markers and computes character offsets on clean text' do
      parsed = described_class.parse_inline_markers('時不利兮{1}騅{/1}不逝。')

      expect(parsed.stripped_text).to eq('時不利兮騅不逝。')
      expect(parsed.ranges[1]).to eq([4, 5])
      expect(parsed.diagnostics).to eq([])
    end

    it 'supports overlapping and enclosed ranges' do
      parsed = described_class.parse_inline_markers('{1}力拔{2}山兮{/1}氣蓋{/2}世。')

      expect(parsed.stripped_text).to eq('力拔山兮氣蓋世。')
      expect(parsed.ranges[1]).to eq([0, 4])
      expect(parsed.ranges[2]).to eq([2, 6])
    end

    it 'diagnoses duplicate, unmatched and unclosed markers' do
      parsed = described_class.parse_inline_markers('{1}a{1}b{/2}{2}c')
      codes = parsed.diagnostics.map(&:code)

      expect(codes.count('ARO-CONTENT-002')).to eq(1)
      expect(codes.count('ARO-CONTENT-001')).to eq(3)
      expect(parsed.ranges).to eq({})
    end
  end
end
