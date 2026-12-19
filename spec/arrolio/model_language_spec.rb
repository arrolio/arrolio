# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Arrolio::ModelLanguage do
  def ast_document(fields)
    Arrolio::ModelLanguage::Document.new(dialect: 'psm', version: '0.1.0', fields: fields)
  end

  def parse_error(source)
    described_class.parse_document(source)
    nil
  rescue Arrolio::LanguageError => e
    e
  end

  it 'parses comments, escapes, numbers and bare words' do
    parsed = described_class.parse_document(<<~'SRC')
      # leading comment
      psm "0.1.0" {
        // inline comment
        text: "line\nquote\"slash\\é😀",
        numbers: [1, -2.5, 1e3],
        flag: true,
        nothing: null,
        bare: left
      }
    SRC
    fields = parsed.fields.to_h

    expect(parsed.dialect).to eq('psm')
    expect(parsed.version).to eq('0.1.0')
    expect(fields['text']).to eq("line\nquote\"slash\\é😀")
    expect(fields['numbers']).to eq([1, -2.5, 1000.0])
    expect(fields['flag']).to be(true)
    expect(fields['nothing']).to be_nil
    expect(fields['bare']).to eq(described_class::Word.new(text: 'left'))
  end

  it 'decodes unicode escapes and surrogate pairs' do
    escape = 92.chr
    source = "psm \"0.1.0\" { text: \"#{escape}u00e9#{escape}uD83D#{escape}uDE00\" }"
    parsed = described_class.parse_document(source)

    expect(parsed.fields.first[1]).to eq('é😀')
    expect(source).to include("#{escape}u00e9")
  end

  it 'prints inline values and multi-line forms canonically' do
    slash = 92.chr
    name = "a\"b\\c\n\t#{1.chr}é"
    doc = ast_document([
                         ['name', name],
                         ['point', Arrolio::ModelLanguage::Call.new(name: 'point',
                                                                    args: [1.0, 2.0])],
                         ['item', Arrolio::ModelLanguage::Form.new(
                           name: 'item', fields: [['id', 'x'], ['pair', [1, 2]]]
                         )],
                         ['empty', Arrolio::ModelLanguage::Form.new(name: 'empty', fields: [])],
                         ['map', Arrolio::ModelLanguage::MapValue.new(
                           fields: [['a', 1], ['b', [true, nil]]]
                         )]
                       ])
    expected = <<~OUT
      psm "0.1.0" {
        name: "a#{slash}"b#{slash}#{slash}c#{slash}n#{slash}t#{slash}u0001é"
        point: point(1.0, 2.0)
        item: item {
          id: "x"
          pair: [1, 2]
        }
        empty: empty
        map: {a: 1, b: [true, null]}
      }
    OUT

    expect(described_class.print_document(doc)).to eq(expected)
    reparsed = described_class.parse_document(expected)
    expect(reparsed.fields[0][1]).to eq(name)
    expect(reparsed.fields[1][1]).to eq(doc.fields[1][1])
  end

  it 'parses through the sealed PARG artifact matching the checked-in grammar' do
    artifact = Arrolio::ModelLanguage::Parser.artifact
    grammar = File.read(File.expand_path('../../data/arrolio/arrolio-model.parg', __dir__))

    expect(artifact.fresh_against?(grammar)).to be(true)
    expect(artifact.run_tests).to be_empty
  end

  it 'reports unexpected characters with source position' do
    error = parse_error("psm \"0.1.0\" {\n  @\n}\n")

    expect(error.message).to include('line 2, column 3: expected')
  end

  it 'reports syntax errors with source position' do
    ['psm "0.1.0" { a: "oops }',
     'psm "0.1.0" { a: [1, 2',
     'psm "0.1.0" { a: rect(1, 2'].each do |source|
      error = parse_error(source)
      expect(error).to be_a(Arrolio::LanguageError)
      expect(error.line).to be_a(Integer)
      expect(error.column).to be_a(Integer)
      expect(error.message).to start_with("line #{error.line}, column #{error.column}: expected")
    end
  end

  it 'rejects duplicate map fields when converting to the contract' do
    error = begin
      Arrolio::Psm::Language.parse('psm "0.1.0" { document: {a: 1, a: 2} }')
    rescue Arrolio::LanguageError => e
      e
    end

    expect(error.message).to include('duplicate field `a`')
  end

  it 'reports invalid unicode escapes' do
    expect(parse_error('psm "0.1.0" { a: "\uD800" }').message).to include('unpaired high surrogate')
    expect(parse_error('psm "0.1.0" { a: "\uZZZZ" }').message).to include('invalid hex digit')
  end
end
