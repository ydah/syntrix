# frozen_string_literal: true

require_relative "../tools/oracle_trace"

RSpec.describe "CRuby parser trace" do
  it "retains shifts, reductions, and lexer state events" do
    trace = <<~'TRACE'
      Starting parse
      Reducing stack by rule 17 (line 1614):
      lex_state: EXPR_BEG -> EXPR_ARG|EXPR_LABEL at line 9900
      cond_stack(push): 0 at line 9901
      cmdarg_stack(pop): 0 at line 9902
      vtable_add:9903: vars(0x1234), value
      -> $$ = nterm $@12 (1.0-1.0: )
      Next token is token "local variable or method" (1.0-1.5: value)
      Shifting token "local variable or method" (1.0-1.5: value)
    TRACE

    expect(OracleTrace.normalize(trace)).to eq([
      "state\tBEG\tARG|LABEL\tparse.y:9900",
      "cond\tpush\t0\tparse.y:9901",
      "cmdarg\tpop\t0\tparse.y:9902",
      "local\tvalue",
      "reduce\t$@\t1.0-1.0\tparse.y:1614",
      "shift\t\"local variable or method\"\t1.0-1.5"
    ])
  end

  it "reports the lookahead that caused the first error and omits recovery" do
    trace = <<~'TRACE'
      Next token is token ')' (1.2-1.3: )
      Error: popping nterm stmt (1.0-1.2: )
      Shifting token error (1.0-1.3: )
    TRACE

    expect(OracleTrace.normalize(trace)).to eq(["error\t')'\t1.2-1.3"])
  end

  it "recognizes EOF as the rejected lookahead" do
    trace = <<~'TRACE'
      Shifting token '(' (1.1-1.2: )
      Now at end of input.
      Error: popping token '(' (1.1-1.2: )
    TRACE

    expect(OracleTrace.normalize(trace)).to eq(["shift\t'('\t1.1-1.2", "error\t\"end-of-input\""])
  end

  it "stops when yacc first shifts a recovery token" do
    trace = <<~'TRACE'
      Now at end of input.
      Shifting token error (1.4-1.4: )
      Reducing stack by rule 17 (line 1614):
      -> $$ = nterm stmt (1.4-1.4: )
    TRACE

    expect(OracleTrace.normalize(trace)).to eq(["error\t\"end-of-input\""])
  end

  it "uses the legacy parser explicitly on Ruby 3.4 and later" do
    expect(OracleTrace.parser_flags("3.3.14")).to eq([])
    expect(OracleTrace.parser_flags("3.4.13")).to eq(["--parser=parse.y"])
    expect(OracleTrace.parser_flags("4.1.0-preview2")).to eq(["--parser=parse.y"])
  end
end
