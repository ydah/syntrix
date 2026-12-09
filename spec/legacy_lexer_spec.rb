# frozen_string_literal: true

RSpec.describe "Ruby 3.0 and 3.1 lexing" do
  it "enters expression-begin state after quoted labels" do
    states = %w[3.0.7 3.1.7 3.2.11].map do |version|
      lexer = Syntrix::Lexer.new(%q({"label": nil}), version: version)
      lexer.lex_state.state!(Syntrix::LexState::EXPR_BEG, 0)
      3.times { lexer.next_token }
      expect(lexer.next_token.symbol).to eq("tLABEL_END")
      lexer.lex_state.state
    end
    beg_label = Syntrix::LexState::EXPR_BEG | Syntrix::LexState::EXPR_LABEL
    arg_labeled = Syntrix::LexState::EXPR_ARG | Syntrix::LexState::EXPR_LABELED
    expect(states).to eq([beg_label, beg_label, arg_labeled])
  end

  it "uses the modifier token from class state before Ruby 3.2" do
    tokens = %w[3.0.7 3.1.7 3.2.11].map do |version|
      lexer = Syntrix::Lexer.new("class if", version: version)
      lexer.lex_state.state!(Syntrix::LexState::EXPR_BEG, 0)
      expect(lexer.next_token.symbol).to eq("keyword_class")
      lexer.next_token.symbol
    end
    expect(tokens).to eq(%w[modifier_if modifier_if keyword_if])
  end

  it "compiles Ruby 3.0 control escapes with their original regexp spelling" do
    examples = {
      %q(/\c\b/) => [:invalid, :valid, :valid],
      %q(/\c\x85/) => [:valid, :invalid, :invalid]
    }
    examples.each do |source, verdicts|
      actual = %w[3.0.7 3.1.7 3.2.11].map { |version| Syntrix::NativeBackend.check(source, version).verdict }
      expect(actual).to eq(verdicts)
    end
  end

  it "accepts escaped spaces before an assignment value in Ruby 3.0 and 3.1" do
    versions = %w[3.0.7 3.1.7 3.2.11]
    ["x =\\ 1", "x +=\\ 1"].each do |source|
      verdicts = versions.map { |version| Syntrix::NativeBackend.check(source, version).verdict }
      expect(verdicts).to eq([:valid, :valid, :invalid])
    end
    expect(versions.map { |version| Syntrix::NativeBackend.check("x \\ 1", version).verdict }).to all(eq(:invalid))
  end

  it "places old newline tokens at the end of the last line examined" do
    sources = {
      "x = 1\n" => [%w[1.5-1.5], %w[1.5-1.6]],
      "x = 1\n# trailing" => [%w[2.9-2.9], %w[1.5-1.6]],
      "x = 1\r\n# comment\r\nx\r\n" => [%w[2.9-2.9 3.1-3.1], %w[1.5-1.7 3.1-3.3]]
    }
    sources.each do |source, (old, modern)|
      traces = %w[3.0.7 3.1.7 3.2.11].map do |version|
        trace = []
        Syntrix::NativeBackend.parse(source, version, trace: trace)
        trace.filter_map { |event| event.delete_prefix("shift\t'\\n'\t") if event.start_with?("shift\t'\\n'\t") }
      end
      expect(traces).to eq([old, old, modern])
    end
  end
end
