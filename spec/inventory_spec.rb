# frozen_string_literal: true

require_relative "../tools/inventory_actions"
require_relative "../tools/inventory_errors"
require_relative "../tools/build_keywords"
require_relative "../lib/syntrix/keywords"

RSpec.describe "CRuby grammar inventories" do
  it "classifies the state and scope effects of each grammar action" do
    grammar = <<~YACC
      %token tIDENTIFIER
      %%
      program: { local_push(p); } tIDENTIFIER { SET_LEX_STATE(EXPR_END); } ;
      %%
    YACC
    rows = ActionInventory.rows(grammar, "parse.y")
    expect(rows.map { |signature, _, tags, _| [signature, tags] }).to contain_exactly(
      ["$@: ", "scope"],
      ["program: $@ tIDENTIFIER", "lex_state"]
    )
  end

  it "records direct C string arguments and ignores nested strings and comments" do
    source = <<~'C'
      // COMPILE_ERROR(iseq, line, "not a call");
      COMPILE_ERROR(iseq, owner("nested"), "Invalid "
                    "break");
      yyerror0(/* ignore "comment" */ "invalid hex escape");
      COMPILE_ERROR(ERROR_ARGS "unknown (%"PRIsVALUE")", name);
      const char *text = "yyerror0(\"not a call\")";
      yyerror0(dynamic_message);
    C
    expect(ErrorInventory.rows(source, "compile.c")).to eq([
      ["compile.c", 2, "COMPILE_ERROR", '"Invalid " "break"'],
      ["compile.c", 5, "COMPILE_ERROR", '"unknown (%" PRIsVALUE ")"']
    ])
    expect(ErrorInventory.rows(source, "parse.y")).to eq([
      ["parse.y", 4, "yyerror0", '"invalid hex escape"']
    ])
  end

  it "shares the generated keyword table for every grammar version" do
    sources = Dir[File.expand_path("../grammars/*/defs/keywords", __dir__)].sort
    expected = sources.to_h do |source|
      version = File.basename(File.dirname(File.dirname(source)))
      [version, KeywordBuilder.read(File.read(source), source)]
    end

    expect(Syntrix::Keywords::TABLES).to eq(expected)
    expect(Ractor.shareable?(Syntrix::Keywords::TABLES)).to be(true)
  end

  it "derives keyword lexer states and modifier terminals from gperf records" do
    records = <<~KEYWORDS
      struct kwtable;
      %%
      def, {keyword_def, keyword_def}, EXPR_FNAME
      if, {keyword_if, modifier_if}, EXPR_VALUE
      undef, {keyword_undef, keyword_undef}, EXPR_FNAME|EXPR_FITEM
      %%
    KEYWORDS
    expect(KeywordBuilder.read(records, "defs/keywords")).to eq(
      "def" => ["keyword_def", "keyword_def", 128],
      "if" => ["keyword_if", "modifier_if", 1],
      "undef" => ["keyword_undef", "keyword_undef", 4224]
    )
  end
end
