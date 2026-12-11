# frozen_string_literal: true

RSpec.describe "Newline lexing" do
  def newline_ranges(source)
    lexer = Syntrix::Lexer.new(source, version: "3.2.11")
    lexer.lex_state.state!(Syntrix::LexState::EXPR_BEG, 1589)
    ranges = []
    loop do
      token = lexer.next_token
      break if token.symbol == "END_OF_INPUT"

      ranges << token.location.trace_range if token.symbol == "'\\n'"
    end
    ranges
  end

  it "keeps the code newline span when looking past standalone comments" do
    expect(newline_ranges("x = 1\n  # first\n# second\nx")).to eq(["1.5-1.6"])
  end

  it "uses the last comment span when the code line ends with a comment" do
    expect(newline_ranges("x = 1 # inline\n  # first\n# second\nx")).to eq(["3.0-3.9"])
  end

  it "skips the newline across comments before a leading call operator" do
    expect(newline_ranges("x = 'x'\n# comment\n  &.size\n")).to eq(["3.8-3.9"])
  end

  it "continues a line before a leading logical operator from Ruby 4.0" do
    %W[a\n&&\sb a\n||\sb a\nand\sb a\n#\sc\nor\sb].each do |source|
      expect(Syntrix.check(source, ruby: "3.4")).not_to be_valid
      expect(Syntrix.check(source, ruby: "4.0")).to be_valid
    end
    %W[a\n&&=\sb a\n||=\sb a\n\n&&\sb].each do |source|
      expect(Syntrix.check(source, ruby: "4.0")).not_to be_valid
    end
  end
end
