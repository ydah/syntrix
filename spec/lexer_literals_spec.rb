# frozen_string_literal: true

require "syntrix/lexer"
require "syntrix/lexer/literals"

RSpec.describe "Literal lexing" do
  def lex(source)
    lexer = Syntrix::Lexer.new(source, version: "3.2.11")
    lexer.lex_state.state!(Syntrix::LexState::EXPR_BEG, 1589)
    tokens = []
    loop do
      token = lexer.next_token
      break if token.symbol == "END_OF_INPUT"

      tokens << token
    end
    tokens
  end

  it "decodes string and character escapes while keeping the original source span" do
    tokens = lex(%q["a\n\u{1f600}\x21";'a\n';?\C-a])

    expect(tokens.select { |token| %w[tSTRING_CONTENT tCHAR].include?(token.symbol) }.map do |token|
      [token.location.slice, token.value]
    end).to eq([[%q[a\n\u{1f600}\x21], "a\n😀!"], [%q[a\n], %q[a\n]], [%q[?\C-a], "\x01"]])
  end

  it "recognizes percent word boundaries, paired delimiters, and quoted symbol lists" do
    tokens = lex(%q[%w(a\ b (c)); %I[x y]])

    expect(tokens.map(&:symbol)).to eq(
      ["tQWORDS_BEG", "' '", "tSTRING_CONTENT", "' '", "tSTRING_CONTENT", "' '", "tSTRING_END", "';'",
       "tSYMBOLS_BEG", "' '", "tSTRING_CONTENT", "' '", "tSTRING_CONTENT", "' '", "tSTRING_END"]
    )
    expect(tokens.filter_map(&:value)).to eq(["a b", "(c)", "x", "y"])
  end

  it "draws the boundary between interpolation and braces nested in the expression" do
    tokens = lex(%q["before#{ {x: "nested"} }and #@variable"])

    expect(tokens.map(&:symbol)).to include("tSTRING_DBEG", "tSTRING_DEND", "tSTRING_DVAR", "tIVAR")
    expect(tokens.select { |token| token.symbol == "tSTRING_DEND" }.size).to eq(1)
    expect(tokens.select { |token| token.symbol == "tSTRING_CONTENT" }.map(&:value)).to eq(["before", "nested", "and "])
  end

  it "visits two deferred heredoc bodies and then resumes the opener line" do
    source = <<~'RUBY'
      p(<<A, <<-'B')
      hello #{@name}
      A
        bye #{2}
        B
      next_line
    RUBY
    tokens = lex(source)

    expect(tokens.select { |token| token.symbol == "tSTRING_CONTENT" }.map(&:value)).to eq(["hello ", "\n", "  bye \#{2}\n"])
    expect(tokens.select { |token| token.symbol == "tSTRING_END" }.map { |token| token.location.slice }).to eq(["<<A", "<<-'B'"])
    expect(tokens.map(&:symbol).count("tSTRING_DBEG")).to eq(1)
    expect(tokens.map { |token| token.location.slice }).to include("next_line")
  end

  it "skips the body of a heredoc declared inside another heredoc's interpolation" do
    source = <<~'RUBY'
      <<~OUTER
        #{<<INNER}
      nested
      INNER
        outer
      OUTER
    RUBY
    tokens = lex(source)

    expect(tokens.select { |token| token.symbol == "tSTRING_CONTENT" }.map(&:value))
      .to eq(["  ", "nested\n", "\n", "  outer\n"])
    expect(tokens.select { |token| token.symbol == "tSTRING_END" }.map { |token| token.location.slice })
      .to eq(["<<INNER", "<<~OUTER"])
  end

  it "reports the end of the opener line at EOF after a final heredoc" do
    trace = []
    result = Syntrix::NativeBackend.parse("p(<<EOF)\nbody\nEOF\n", "3.2.11", trace: trace)

    expect(result.verdict).to eq(:valid)
    expect(trace.grep(/\Ashift\t/).last).to eq("shift\t\"end-of-input\"\t1.9-1.9")
  end

  it "emits a content token when an indented heredoc escapes a line ending" do
    source = <<~'RUBY'
      p(<<-EOF)
      first \
      second
      EOF
    RUBY
    content = lex(source).select { |token| token.symbol == "tSTRING_CONTENT" }

    expect(content.map { |token| [token.value, token.location.trace_range] })
      .to eq([["first ", "2.0-2.8"], ["second\n", "1.2-1.8"]])
  end

  it "preserves regular expression escapes and emits options and quoted label terminators" do
    tokens = lex(%q[regexp = /\d+\/foo/im; symbol = :"foo"; command = `ls`; {"foo": 'value'}])

    expect(tokens.select { |token| token.symbol == "tSTRING_CONTENT" }.map(&:value))
      .to eq([%q[\d+/foo], "foo", "ls", "foo", "value"])
    expect(tokens.find { |token| token.symbol == "tREGEXP_END" }.value).to eq(Regexp::IGNORECASE | Regexp::MULTILINE)
    expect(tokens.map(&:symbol)).to include("tSYMBEG", "tXSTRING_BEG", "tLABEL_END")
  end

  it "reports unterminated literals and invalid escapes as lexical errors" do
    error = Syntrix::Lexer::LexError
    expect { lex(%q["unterminated]) }.to raise_error(error, "unterminated string meets end of file")
    expect { lex(%q["\xg"]) }.to raise_error(error, "invalid hex escape")
    expect { lex(%q[/abc/z]) }.to raise_error(error, "unknown regexp option - z")
    expect { lex("<<EOF\nmissing\n") }.to raise_error(error, %(can't find string "EOF" anywhere before EOF))
  end
end
