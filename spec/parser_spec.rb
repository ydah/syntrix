# frozen_string_literal: true

RSpec.describe "Deterministic LALR parsing" do
  let(:table) { Syntrix::Table.read(File.join(__dir__, "fixtures/calc.txt")) }

  def parse(input)
    events = []
    source = Syntrix::Source.new(input.join)
    symbols = input.each_with_index.map do |item, index|
      name = item == "1" ? "NUMBER" : "'#{item}'"
      Syntrix::Lexeme.new(name, item, source.location(index, index + 1))
    end
    symbols << Syntrix::Lexeme.new("YYEOF", nil, source.location(input.length, input.length))
    result = Syntrix::Parser.new(table, trace: events).parse(symbols.each)
    [result, events]
  end

  it "shifts and reduces a parenthesized sum" do
    result, events = parse(%w[( 1 + 1 )])
    expect(result.verdict).to eq(:valid)
    expect(events.grep(/\Ashift\t/)).to include("shift\tNUMBER\t1.1-1.2")
    expect(events.grep(/\Areduce\t/)).to include(a_string_matching(/\Areduce\tinput\t1\.0-1\.5\t/))
  end

  it "reports the failing lookahead and its expected terminal identifiers" do
    result, events = parse(%w[1 + )])
    expect(result.verdict).to eq(:invalid)
    expect(result.token.location.slice).to eq(")")
    expect(result.expected).to include("NUMBER")
    expect(events.last).to eq("error\t')'\t1.2-1.3")
  end

  it "runs the default reduction before requesting the next token" do
    observed = []
    ruby_table = Syntrix::Table.fetch("3.2.11")
    source = Syntrix::Source.new("")
    stream = Enumerator.new do |tokens|
      observed << :lex
      tokens << Syntrix::Lexeme.new("END_OF_INPUT", nil, source.location(0, 0))
    end
    reduce = ->(context) { observed << context.signature }
    expect(Syntrix::Parser.new(ruby_table, reduce: reduce).parse(stream).verdict).to eq(:valid)
    expect(observed.first).to eq("$@: ")
    expect(observed).to include(:lex)
  end
end
