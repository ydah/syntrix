# frozen_string_literal: true

require "syntrix/native_features"

RSpec.describe Syntrix::NativeFeatures do
  def collect(source, target: "2.5", version: "4.0.10", warnings_only: false)
    lexer = Syntrix::Lexer.new(source, version: version)
    actions = Syntrix::Actions.new(lex_state: lexer.lex_state, scope: lexer.scope, profile: lexer.profile)
    features = described_class.new(target, warnings_only: warnings_only, scope: lexer.scope)
    reduce = lambda do |rule|
      features.call(rule)
      actions.call(rule)
    end
    result = Syntrix::Parser.new(Syntrix::Table.fetch(version), reduce: reduce).parse(lexer)
    expect(result.verdict).to eq(:valid), "#{version} failed to parse #{source.inspect}: #{result.token.inspect}"
    features.hits
  end

  {
    endless_range: ["1..", ".."], beginless_range: ["..1", ".."],
    pattern_matching: ["case value; in 1; true; end", "in"],
    hash_pattern: ["case value; in {}; true; end", "{}"],
    find_pattern: ["case value; in [*, 1, *]; true; end", "*, 1, *"],
    rightward_assignment: ["value => x", "=>"], implicit_hash_value: ["{ x: }", "x:"],
    pin_expression: ["case value; in ^(1); true; end", "^"],
    endless_method: ["def f = 1", "="], endless_command: ["def f = puts :ok", "puts :ok"],
    comment_in_method_chain: ["object\n # Comment\n .to_s", "."],
    forwarding_arguments: ["def f(...); g(...); end", "..."],
    leading_forwarding_arguments: ["def f(a, ...); g(a, ...); end", "..."],
    no_keywords_parameter: ["def f(**nil); end", "**nil"],
    anonymous_block_parameter: ["def f(&); g(&); end", "&"],
    anonymous_rest_forwarding: ["def f(*); g(*); end", "*"],
    anonymous_keyword_forwarding: ["def f(**); g(**); end", "**"],
    conditional_exit_value: ["def f; [(if guard; 1; else; return; end)]; end", "return"],
    missing_branch_exit_value: ["def f; [(if guard; return; end)]; end", "return"],
    leading_logical_operator: ["a\n  || b", "||"]
  }.each do |feature, (source, location)|
    it "locates #{feature} in #{source.inspect}" do
      hits = collect(source).select { |hit| hit.rule.feature == feature }
      expect(hits.map { |hit| hit.location.slice }).to include(location)
    end
  end

  {
    endless_range: "1..2", beginless_range: "1...2", pattern_matching: "case x; when 1; true; end",
    hash_pattern: "case x; in [1]; true; end", find_pattern: "case x; in [1, *]; true; end",
    rightward_assignment: "x = 1", implicit_hash_value: "{ x: 1 }",
    pin_expression: "x = 1; case value; in ^x; true; end",
    endless_method: "def f; 1; end", endless_command: "def f = puts(:ok)",
    comment_in_method_chain: "object # Inline comment\n .to_s",
    forwarding_arguments: "def f(*xs); g(*xs); end",
    leading_forwarding_arguments: "def f(...); g(...); end",
    no_keywords_parameter: "def f(**kwargs); end", anonymous_block_parameter: "def f(&blk); g(&blk); end",
    anonymous_rest_forwarding: "def f(*xs); g(*xs); end",
    anonymous_keyword_forwarding: "def f(**kw); g(**kw); end",
    conditional_exit_value: "def f; if guard; return; end; end",
    missing_branch_exit_value: "def f; [(if guard; 1; else; return; end)]; end",
    leading_logical_operator: "a ||\n  b"
  }.each do |feature, source|
    it "does not report #{feature} in #{source.inspect}" do
      expect(collect(source).map { |hit| hit.rule.feature }).not_to include(feature)
    end
  end

  it "reports the predicate warning for Ruby 2.7" do
    hits = collect("value in [1]", target: "2.7", version: "2.7.8", warnings_only: true)
    expect(hits.map { |hit| [hit.rule.feature, hit.location.slice] }).to eq([[:match_predicate, "in"]])
    expect(collect("case value; in [1]; true; end", target: "2.7", version: "2.7.8", warnings_only: true)).to be_empty
  end

  it "finds the older binding of rescue in multiple assignment" do
    hits = collect("a, b = 1, 2 rescue nil", target: "2.6", version: "2.6.10", warnings_only: true)
    expect(hits.map { |hit| [hit.rule.feature, hit.location.slice] }).to eq([[:multi_assignment_rescue, "rescue"]])
    expect(collect("a = 1 rescue nil; a, b = 1, 2", target: "2.6", version: "2.6.10", warnings_only: true)).to be_empty
  end

  it "keeps numbered parameter warning locations in source order and block scope" do
    hits = collect("items.map { _1; def helper; _9; end; _2 }; _8; items.map { _3 }",
      target: "2.6", version: "2.6.10", warnings_only: true)
    expect(hits.map { |hit| hit.location.slice }).to eq(%w[_1 _2 _3])
    expect(collect("items.map { |x| _1 }; _9", target: "2.6", version: "2.6.10", warnings_only: true)).to be_empty
  end

  it "warns about a bare it call in a block without explicit parameters" do
    hits = collect("items.map { it }; items.map { |n| it }; items.map { it = 1; it }; items.map { it(); self.it }",
      target: "3.3", version: "3.3.14", warnings_only: true)
    expect(hits.map { |hit| [hit.rule.feature, hit.location.slice] }).to eq([[:implicit_it, "it"]])
  end

  it "warns about it read by a hash shorthand in a block without explicit parameters" do
    hits = collect("items.map { {it:} }; items.map { |n| {it:} }; items.map { {it: 1} }",
      target: "3.3", version: "3.3.14", warnings_only: true)
    expect(hits.map { |hit| [hit.rule.feature, hit.location.slice] }).to eq([[:implicit_it, "it"]])
  end

  it "resumes block warnings after leaving a nested method" do
    result = Syntrix.check("items.map { def helper; it; end; it }", ruby: "3.3")

    expect(result).to be_valid
    expect(result.diagnostics.map { |diagnostic| [diagnostic.feature, diagnostic.column] }).to eq([[:implicit_it, 33]])
  end

  it "contains every direct signature in the reference grammar" do
    expect(Syntrix::Table.fetch("4.0.10").rule_keys).to include(*described_class::REDUCTIONS.keys)
  end

  ["[*%s]", "{%s => 0}", "{key: %s}", "{**%s}", "call(%s)", "%s.to_s", "x = %s", "x, y = %s", "%s && true"].each do |template|
    it "finds a conditional exit in the value used by #{template}" do
      value = "(if guard; 1; else; return; end)"
      hits = collect("def f; #{format(template, value)}; end")
      expect(hits.map { |hit| [hit.rule.feature, hit.location.slice] }).to include([:conditional_exit_value, "return"])
    end
  end
end
