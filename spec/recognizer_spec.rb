# frozen_string_literal: true

RSpec.describe "LALR recognition" do
  let(:table) { Syntrix::Table.read(File.join(__dir__, "fixtures/calc.txt")) }

  def recognize(table, symbols, stack_limit: 64)
    tokens = symbols.map do |names|
      Syntrix::TokenBridge::Token.new(Array(names).map { |name| table.terms.fetch(name) }, :TEST, nil)
    end
    Syntrix::Recognizer.new(table, stack_limit: stack_limit).check(tokens)
  end

  it "reduces a parenthesized expression before accepting" do
    result = recognize(table, ["'('", "NUMBER", "'+'", "NUMBER", "')'", "YYEOF"])
    expect(result.verdict).to eq(:valid)
  end

  it "reports the rejected token and its expected terminals" do
    result = recognize(table, ["NUMBER", "'+'", "')'", "YYEOF"])
    expect(result.verdict).to eq(:invalid)
    expect(result.expected).to include("NUMBER")
  end

  it "keeps alternative stacks when only one can finish" do
    result = recognize(table, [["NUMBER", "'('"], "NUMBER", "')'", "YYEOF"])
    expect(result.verdict).to eq(:valid)
  end

  it "rejects a token when every alternative stops" do
    result = recognize(table, [["NUMBER", "'('"], "')'"])
    expect(result.verdict).to eq(:invalid)
    expect(result.expected).to include("YYEOF", "NUMBER")
  end

  it "reports the closing parenthesis when Ruby 3.0 expects a block parameter name" do
    source = "def f(&) = g(&)"
    table = Syntrix::Table.fetch("3.0.7")
    bridge = Syntrix::TokenBridge.new(table.terms)
    tokens = bridge.tokens(Prism.lex(source, version: "3.3.0").value)

    result = Syntrix::Recognizer.new(table).check(tokens)
    expect(result.verdict).to eq(:invalid)
    expect(result.token.location.start_offset).to eq(7)
    expect(result.token.location.slice).to eq(")")
    expect(result.expected).to include("tIDENTIFIER")
  end

  it "stops when the number of distinct stacks exceeds the limit" do
    result = recognize(table, [["NUMBER", "'('"]], stack_limit: 1)
    expect(result.verdict).to eq(:inconclusive)
  end
end
