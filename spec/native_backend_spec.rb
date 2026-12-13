# frozen_string_literal: true

require "syntrix"

RSpec.describe Syntrix::NativeBackend do
  def check(source)
    described_class.check(source, "3.2.11")
  end

  it "restores class scope after a method body" do
    expect(check("class A; def f; end; X = 1; end")).to be_valid
  end

  it "declares numbered parameters through the index which was read" do
    trace = []
    result = described_class.parse("[0].each { _2 -1 }", "3.2.11", trace: trace)

    expect(result.verdict).to eq(:valid)
    expect(trace.grep(/\Alocal\t/)).to eq(["local\t_1", "local\t_2"])
  end

  {
    "_1 = 1" => "_1 is reserved for numbered parameter",
    "def f(_1); end" => "_1 is reserved for numbered parameter",
    "[0].each { |x| _1 }" => "ordinary parameter is defined",
    "def f(a = a); end" => "circular argument reference - a",
    "def f(a, a); end" => "duplicated argument name",
    "def f(A); end" => "formal argument cannot be a constant",
    "def f(@a); end" => "formal argument cannot be an instance variable",
    "def f(a?:); end" => "formal argument must be local variable",
    "proc { |a!: 1| }" => "formal argument must be local variable",
    "def f(A: 1); end" => "formal argument cannot be a constant",
    "[0].each { |x| { _1: } }" => "ordinary parameter is defined",
    "def f(a = { a: }); end" => "circular argument reference - a"
  }.each do |source, message|
    it "reports #{message} for #{source}" do
      result = check(source)
      expect(result.diagnostics.map(&:message)).to eq([message])
    end
  end

  it "rejects an oversized regexp interval without letting Onigmo abort the process" do
    expect(check("/|{100001}/").diagnostics.map(&:message)).to eq(["too big number for repeat range: /|{100001}/"])
    expect(check("/a{1,100001/").diagnostics.map(&:message)).to eq(["too big number for repeat range: /a{1,100001/"])
    expect(check("/a{100000}/; /[]{100001}]/; /\\{100001}/")).to be_valid
    expect(check("/a # \\u{1234567}\nb/x; /a # {200000}\nb/x")).to be_valid
    expect(check("/a # {2}\nb{100001}/x")).not_to be_valid
  end

  it "compiles a regexp in the source encoding" do
    {
      "binary" => ['/\\A\\x00[^\\xff]*\\xff/', '/a#{1}\\xff/'], "us-ascii" => ['/\\xff/'],
      "iso-8859-1" => ['/\\xff/'], "euc-jp" => ['/\\xa4\\xa2/'], "cp932" => ['/\\x82\\xa0/']
    }.each do |encoding, sources|
      sources.each do |source|
        expect(check("# encoding: #{encoding}\n#{source}\n")).to be_valid, "#{encoding}: #{source}"
      end
    end
    expect(check('/\\xff/')).not_to be_valid
    expect(check("# encoding: cp932\n/a\#{1}\\xff/\n")).not_to be_valid
    expect(check("# encoding: us-ascii\n/\\xff\\u3042/\n").diagnostics.map(&:message))
      .to eq(['UTF-8 character in non UTF-8 regexp: /\\xff\\u3042/'])
  end

  it "keeps backslashes of a literal part in a dynamic regexp error message" do
    expect(check('/\\0\\x80#{s}/').diagnostics.map(&:message)).to eq(["invalid multibyte escape: /\\0\\x80/"])
  end

  it "checks octal escapes above 0177 in a literal part of a dynamic regexp" do
    expect(check('/a#@a\\777/').diagnostics.map(&:message)).to eq(["invalid escape code: /\\777/"])
    expect(check('/\\377#{s}/').diagnostics.map(&:message)).to eq(["invalid multibyte escape: /\\377/"])
    expect(check('/(a)#{s}\\1/; /#{s}\\12/; /#{s}\\177/; /#{s}\\200/n')).to be_valid
  end

  it "checks the escapes in each literal part of a dynamic regexp" do
    expect(check('/ab(\\x80#{s}/').diagnostics.map(&:message)).to eq(["invalid multibyte escape: /ab(\\x80/"])
    %w[\\u \\u30 \\M-a \\xE3\\x81 \\u{D800}].each do |escape|
      expect(check("/#{escape}\#{s}/")).not_to be_valid, escape
    end
    expect(check('/(#{s}/; /\\1#{s}/; /\\k<a>#{s}/; /\\p{Foo}#{s}/; /\\c#{s}/; /\\C-a#{s}/; /\\xE3\\x81\\x82#{s}/; /\\x80#{s}/n')).to be_valid
  end

  it "accepts a comment in a regexp group name only on Ruby 3.2" do
    source = "/(?<a(?#c)b>x)/"
    expect(Syntrix.check(source, ruby: "3.1").diagnostics.map(&:message)).to eq(["invalid group name <a(?#c)b>x)>: #{source}"])
    expect(Syntrix.check(source, ruby: "3.3").diagnostics.map(&:message)).to eq(["invalid group name <a(?#)b>x)>: #{source}"])
    expect(Syntrix.check("#{source} =~ 'x'; ab; /(?<ab>x)\\k<a(?#c)b>/", ruby: "3.2")).to be_valid
    expect(Syntrix.check("/(?<ab>x)\\k<a(?#c)b>/", ruby: "4.0")).not_to be_valid
    expect(Syntrix.check("/[(?<a(?#c)b>x)]/; /(?<=a(?#c))b/; /(?<ab>x)(?#c)/", ruby: "4.0")).to be_valid
  end

  it "compiles a regexp whose interpolations are all plain string literals" do
    expect(check('/a#{"("}/').diagnostics.map(&:message)).to eq(["end pattern with unmatched parenthesis: /a(/"])
    expect(check('/#{"a" "("}/')).not_to be_valid
    expect(check('/#{"\\x80"}/')).not_to be_valid
    expect(check('/#{"("}#{")"}/; /a#{x}(/; /a#{"#{x}"}(/')).to be_valid
  end

  it "keeps return with a command block a void value from Ruby 3.4.13" do
    expect(Syntrix.check("x = return a b do end", ruby: "3.3")).to be_valid
    expect(Syntrix.check("x = return a b do end", ruby: "3.4").diagnostics.map(&:message)).to eq(["void value expression"])
    expect(Syntrix.check("def f; return a b do end; end", ruby: "3.4")).to be_valid
  end

  it "compiles regexps without printing Ruby's warnings about them" do
    expect { expect(check("p /a**/; p /[aa]/")).to be_valid }.not_to output.to_stderr
  end

  it "allows underscore-prefixed duplicate parameters and shadowing in nested blocks" do
    expect(check("def f(_a, _a); [1].each { |_a| _a }; end")).to be_valid
  end

  it "registers the capture names from the regexp on the left of =~" do
    trace = []
    result = described_class.parse("/(?<cap>.*)/ =~ 'x'; cap / 2", "3.2.11", trace: trace)
    expect(result.verdict).to eq(:valid)
    expect(trace).to include("local\tcap")
  end

  it "rejects an invalid static regexp and accepts dynamic patterns" do
    expect(check("/(/ ").diagnostics.first.message).to include("end pattern with unmatched parenthesis")
    expect(check(%q[/#{pattern}(/])).to be_valid
  end

  it "returns the same shareable result from a Ractor" do
    source = "f { _1 + 1 }"
    expected = Syntrix.check(source, ruby: "3.2")
    actor = Ractor.new(source) { |text| Syntrix.check(text, ruby: "3.2") }
    actual = actor.respond_to?(:value) ? actor.value : actor.take
    expect(actual).to eq(expected)
    expect(Ractor.shareable?(actual)).to be(true)
  end

  it "reads encoding comments the way parse.y does" do
    unknown = ["unknown encoding name: bogus"]
    {
      "# coding: bogus" => unknown, "# coding = bogus" => unknown, "# vim: set fileencoding=bogus :" => unknown,
      "# -*- mode: ruby; coding: bogus -*-" => unknown, "#!ruby\n# coding: bogus" => unknown,
      "# coding: utf-16le" => ["UTF-16LE is not ASCII compatible"],
      "# coding=bogus" => [], "#!ruby coding:bogus" => [], "p 1 # coding: bogus" => [], "\n# coding: bogus" => []
    }.each do |source, messages|
      expect(check(source).diagnostics.map(&:message)).to eq(messages), source
    end
  end

  it "rejects a UTF-8 escape mixed with source-encoded characters in one string content" do
    a = "\x82\xA0".b
    mixed = ["UTF-8 mixed within Windows-31J source"]
    expect(check("# encoding: cp932\np \"\\u3042#{a}\"\n".b).diagnostics.map(&:message)).to eq(mixed)
    expect(check("# encoding: cp932\np \"\\xff\\u3042\"\n".b).diagnostics.map(&:message)).to eq(mixed)
    expect(check("# encoding: binary\np \"\\u3042\\xff\"\n").diagnostics.map(&:message)).to eq(["UTF-8 mixed within ASCII-8BIT source"])
    expect(check("# encoding: cp932\np \"\\u3042\#{1}#{a}\", %W[\\u3042 #{a}], '\\u3042#{a}'\n".b)).to be_valid
    expect(check("p \"\\u3042\\xff\"")).to be_valid
  end

  it "continues a line after the body of a heredoc opened on it" do
    expect(check("<<A\\\nA\n; <<A\\\nx\nA\n+ 1\n; p(<<A, <<B\\\nx\nA\ny\nB\n)\n")).to be_valid
    expect(check("p <<A, \\\n1\nx\nA\n")).not_to be_valid
  end

  it "keeps the line after a heredoc escape that reads the newline" do
    expect(check("<<E\n\\c\nE\n")).not_to be_valid
    expect(check("<<~E\n  a\\M-\n  E\n")).not_to be_valid
    expect(check("<<E\n\\c\nE\nE\n; <<~E\n  a\\C-\n  E\n  E\n; <<'E'\n\\c\nE\n")).to be_valid
  end

  it "reports incompatible encodings in adjacent string literals" do
    {
      '"\\xff" "\\u3042"' => "ASCII-8BIT / UTF-8", '"\\u3042" "a" "\\xff"' => "UTF-8 / ASCII-8BIT",
      '"#{1}\\xff" "\\u3042#{2}"' => "ASCII-8BIT / UTF-8", '"\\xff" "" "\\u3042"' => "ASCII-8BIT / UTF-8"
    }.each do |source, encodings|
      expect(check("# encoding: binary\np(#{source})\n").diagnostics.map(&:message))
        .to eq(["string literal encodings differ (#{encodings})"]), source
    end
    expect(check("# encoding: binary\np(\"\\xff\" \"\#{1}\\u3042\", \"\\xff\#{1}\" \"\\u3042\", \"\\xff\" \"\\u0041\")\n")).to be_valid
  end

  it "reads a Unicode property name as the target Ruby knows it" do
    expect(Syntrix.check('/\\p{Ext_Pict}/', ruby: "3.0").diagnostics.map(&:message))
      .to eq(['invalid character property name {Ext_Pict}: /\\p{Ext_Pict}/'])
    expect(Syntrix.check('/[\\p{^EBase}a]/', ruby: "3.1")).to be_valid
    expect(Syntrix.check('/\\p{Sunuwar}/', ruby: "3.4")).not_to be_valid
    expect(Syntrix.check('/\\p{Sunuwar}/', ruby: "4.0")).to be_valid
    expect(Syntrix.check('/\\p{Sunuwar}\\p{Foo}/', ruby: "4.0").diagnostics.map(&:message))
      .to eq(['invalid character property name {Foo}: /\\p{Sunuwar}\\p{Foo}/'])
  end

  it "reads a non-ASCII string in a US-ASCII source as ASCII-8BIT" do
    expect(check("# encoding: us-ascii\np(:\"\\xff\", {\"\\xff\": 1}, %I[\\xff], ?\\xff)\n")).to be_valid
    ['"\\xff" "\\u3042"', '?\\xff "\\u3042"'].each do |source|
      expect(check("# encoding: us-ascii\np(#{source})\n").diagnostics.map(&:message))
        .to eq(["string literal encodings differ (ASCII-8BIT / UTF-8)"]), source
    end
  end

  it "folds a character literal interpolated into a regexp" do
    expect(check('/#{?(}/')).not_to be_valid
  end

  it "reports incompatible encodings in a continued heredoc" do
    euc = "あ".encode(Encoding::EUC_JP).b
    source = "# coding: euc-jp\ns = <<-EOF\n".b + euc + " \\\n\\u3042\nEOF\n"

    expect(check(source).diagnostics.map(&:message)).to eq(["string literal encodings differ (EUC-JP / UTF-8)"])
  end

  it "rejects an unrecognized backslash in the Ruby 2.5 grammar" do
    result = described_class.check("item = \\x", "2.5.9")
    expect(result.verdict).to eq(:invalid)
    expect(result.diagnostics.map(&:code)).to eq(["SX-E001"])
  end

  it "checks a conditional operand under Ruby 2.5 rules" do
    source = "def f; (if condition; 1; else; return; end) + 2; end"
    expect(described_class.check(source, "2.5.9").diagnostics.map(&:message)).to eq(["void value expression"])
    expect(described_class.check(source, "2.6.10")).to be_valid
  end

  it "keeps a statement list's end at the start of a following comment" do
    trace = []
    source = "if check\n  work # inline\n# standalone\nend\n"

    described_class.parse(source, "3.2.11", trace: trace)
    expect(trace).to include("reduce\tcompstmt\t2.2-3.0\tparse.y:1683")
  end

  it "recognizes a stray closing brace without popping the command stack" do
    trace = []
    result = described_class.parse("1 }", "3.2.11", trace: trace)

    expect(result.token.symbol).to eq("tSTRING_DEND")
    expect(trace).not_to include("cond\tpop\t0\tparse.y:10337")
  end

  it "lexes a spaced namespace prefix in argument position" do
    trace = []

    result = described_class.parse("f :: C", "3.2.11", trace: trace)

    expect(result.verdict).to eq(:valid)
    expect(trace).to include("state\tCMDARG\tBEG\tparse.y:10347")
  end
end
