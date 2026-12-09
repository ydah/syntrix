# frozen_string_literal: true

RSpec.describe "Numeric literals" do
  def lexer(input, version = "3.2.11")
    scanner = Syntrix::Lexer.new(input, version: version)
    scanner.lex_state.state!(Syntrix::LexState::EXPR_BEG, 1589)
    scanner
  end

  def token(input, version = "3.2.11")
    lexer(input, version).next_token
  end

  {
    "0" => 0, "1_234" => 1234, "012" => 10, "0_7" => 7, "0o1_2" => 10,
    "0Xf_f" => 255, "0b10_10" => 10, "0D01_2" => 12, "+0xF" => 15
  }.each do |input, expected|
    it "reads #{input} as an integer" do
      result = token(input)
      expect([result.symbol, result.value, result.location.slice]).to eq(["tINTEGER", expected, input])
    end
  end

  {
    "0.005_0" => ["tFLOAT", 0.005], "1e-2" => ["tFLOAT", 0.01],
    "1_0E+1_0" => ["tFLOAT", 1.0e11], "1.25r" => ["tRATIONAL", Rational(5, 4)],
    "0xffr" => ["tRATIONAL", Rational(255)], "0ri" => ["tIMAGINARY", Complex(0, Rational(0))],
    "+2.50ri" => ["tIMAGINARY", Complex(0, Rational(5, 2))],
    "1e2i" => ["tIMAGINARY", Complex(0, 100.0)]
  }.each do |input, (symbol, expected)|
    it "reads #{input} as #{symbol}" do
      result = token(input)
      expect([result.symbol, result.value, result.location.slice]).to eq([symbol, expected, input])
      expect(result.value).to be_instance_of(expected.class)
    end
  end

  it "leaves unary minus as a distinct operator token" do
    input = lexer("-1r")
    minus = input.next_token
    numeric = input.next_token
    expect([minus.symbol, minus.location.slice]).to eq(["tUMINUS_NUM", "-"])
    expect([numeric.symbol, numeric.value, numeric.location.slice]).to eq(["tRATIONAL", Rational(1), "1r"])
  end

  it "leaves receiver dots, range operators, and invalid suffixes for the next token" do
    {"1.to_s" => "1", "1..2" => "1", "1ria" => "1", "1i_" => "1", "1iあ" => "1", "1e2r" => "1e2"}.each do |input, numeric|
      expect(token(input).location.slice).to eq(numeric)
    end
  end

  it "includes an incomplete exponent in the older token's span only at end of input" do
    expect(token("1e").location.slice).to eq("1e")
    expect(token("1.5e").value).to eq(1.5)
    expect(token("1e\n").location.slice).to eq("1")
    expect(token("1e", "3.3.14").location.slice).to eq("1")
  end

  {
    "0x" => "numeric literal without digits", "0b2" => "numeric literal without digits",
    "0o_7" => "numeric literal without digits", "0dX" => "numeric literal without digits",
    "0128" => "Invalid octal digit", "0o9" => "Invalid octal digit",
    "1__2" => "trailing `_' in number", "0xA_" => "trailing `_' in number",
    "1.2_" => "trailing `_' in number", "0_" => "trailing `_' in number",
    "1e+" => "trailing `+' in number", "1e-_1" => "trailing `-' in number"
  }.each do |input, message|
    it "rejects #{input} with #{message}" do
      expect { token(input) }.to raise_error(Syntrix::Lexer::LexError, /#{Regexp.escape(message)}/)
    end
  end

  it "preserves the target version's trailing separator message" do
    expect { token("1_", "4.1.0-preview2") }.to raise_error(Syntrix::Lexer::LexError, /trailing '_' in number/)
  end

  it "uses the parse.y range for malformed separators adjacent to punctuation" do
    expect { token("1_.2") }.to raise_error(Syntrix::Lexer::LexError) { |error| expect(error.location.slice).to eq("1_.") }
    expect { token("1_e2") }.to raise_error(Syntrix::Lexer::LexError) { |error| expect(error.location.slice).to eq("1") }
  end

  it "rejects a following fraction in the suffix check on Ruby 2.5 and 2.6" do
    %w[2.5.9 2.6.10].each do |version|
      expect { token("0xFF.1", version) }.to raise_error(Syntrix::Lexer::LexError, "unexpected fraction part after numeric literal")
    end
    expect(token("0xFF.1", "2.7.8").location.slice).to eq("0xFF")
  end

  it "reports the full attempted literal for a leading dot followed by digits" do
    message = "no .<digit> floating literal anymore; put 0 before dot"
    expect { token(".03_0r") }.to raise_error(Syntrix::Lexer::LexError, message) do |error|
      expect(error.location.slice).to eq(".03_0r")
    end
    expect { token(".9_") }.to raise_error(Syntrix::Lexer::LexError, "trailing `_' in number")
  end

  it "distinguishes an extra fraction after a numeric digit from one after a suffix" do
    {"1.2.345" => "unexpected fraction part after numeric literal",
      "0xAFF.345" => "no .<digit> floating literal anymore; put 0 before dot"}.each do |input, message|
      scanner = lexer(input)
      scanner.next_token
      expect { scanner.next_token }.to raise_error(Syntrix::Lexer::LexError, message) do |error|
        expect(error.location.slice).to eq(".345")
      end
    end
  end
end
