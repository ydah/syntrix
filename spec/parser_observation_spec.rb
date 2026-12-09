# frozen_string_literal: true

RSpec.describe "Parser observations" do
  it "records each lexer read once, including a rejected lookahead" do
    version = "3.2.11"
    lexer = Syntrix::Lexer.new("x = 1 )", version: version)
    parser = Syntrix::Parser.new(Syntrix::Table.fetch(version), reduce: Syntrix::Actions.new(lex_state: lexer.lex_state, scope: lexer.scope, profile: lexer.profile))
    tokens = []

    result = parser.parse(lexer, tokens: tokens)

    expect(result.verdict).to eq(:invalid)
    expect(tokens.map { |token| token.location.slice }).to eq(["x", "=", "1", ")"])
    expect(tokens.last).to equal(result.token)
  end

  it "uses the supplied path for both directions of numbered parameter conflicts" do
    version = "3.2.11"
    cases = {"f { _1; g { _2 } }" => "outer", "f { g { _1 }; _2 }" => "inner"}
    cases.each do |source, conflict|
      lexer = Syntrix::Lexer.new(source, version: version)
      actions = Syntrix::Actions.new(lex_state: lexer.lex_state, scope: lexer.scope, profile: lexer.profile, path: "example.rb")
      parser = Syntrix::Parser.new(Syntrix::Table.fetch(version), reduce: actions)

      expect { parser.parse(lexer) }.to raise_error(Syntrix::Actions::SemanticError, /example\.rb:1: #{conflict} block here/)
    end
  end
end
