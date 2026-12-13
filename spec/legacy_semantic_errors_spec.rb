# frozen_string_literal: true

RSpec.describe "CRuby semantic errors" do
  it "forwards the block supplied by ... in Ruby 3.1 through 3.3" do
    source = "def f(...); g(&); end"
    %w[3.1 3.2 3.3].each do |version|
      expect(Syntrix.check(source, ruby: version)).to be_valid
    end
    %w[3.0 3.4].each do |version|
      expect(Syntrix.check(source, ruby: version).verdict).to eq(:invalid)
    end
    expect(Syntrix.minimum_version(source)).to eq("3.1")
  end

  it "forwards the block through a nested block and a singleton method receiver" do
    source = "def f(x, ...); h { def (g(&)).m; end }; end"
    %w[3.1 3.3].each do |version|
      expect(Syntrix.check(source, ruby: version)).to be_valid
    end
  end

  it "forwards the block inside a heredoc interpolation" do
    source = <<~'RUBY'
      def f(...); <<~TEXT
        #{g(&)}
      TEXT
      end
    RUBY
    expect(Syntrix.check(source, ruby: "3.3")).to be_valid
  end

  it "allows return in a class body after a method definition in Ruby 3.4 and 4.0" do
    source = "class A\n  x { def m; end }\n  return\nend"
    expect(Syntrix.check(source, ruby: "3.3")).not_to be_valid
    expect(Syntrix.check(source, ruby: "3.4")).to be_valid
    expect(Syntrix.check(source, ruby: "4.0")).to be_valid
    ["class A\n  class B\n    def m; end\n  end\n  return\nend", "class A\n  def m; end\n  class B\n    return\n  end\nend",
      "class A\n  END { def m; end }\n  return\nend"].each do |rejected|
      expect(Syntrix.check(rejected, ruby: "4.0")).not_to be_valid, rejected
    end
  end

  it "rejects block forwarding without ... in the enclosing method body" do
    ["def f; g(&); end", "def f(...); def m; g(&); end; end",
      "def f(x = g(&), ...); end", "def f(...); class << self; g(&); end; end"].each do |source|
      %w[3.1 3.3].each do |version|
        expect(Syntrix.check(source, ruby: version).verdict).to eq(:invalid), source
      end
    end
  end

  it "rejects an inner anonymous block parameter conflicting with ... in Ruby 3.3" do
    source = "def f(...); h { |&| g(&) }; end"
    expect(Syntrix.check(source, ruby: "3.2")).to be_valid
    expect(Syntrix.check(source, ruby: "3.3").verdict).to eq(:invalid)
  end

  it "accepts yield in a method's rescue exceptions" do
    Syntrix.supported_versions.each do |version|
      expect(Syntrix.check("def f; rescue yield; end", ruby: version)).to be_valid
    end
    expect(Syntrix.check("def self.f; rescue A; rescue g(yield); end", ruby: "3.2")).to be_valid
  end

  it "accepts yield in a heredoc interpolated in a method rescue exception" do
    source = <<~'RUBY'
      def f; rescue <<~TEXT
        #{yield}
      TEXT
      end
    RUBY
    expect(Syntrix.check(source, ruby: "3.2")).to be_valid
  end

  it "allows yield in a top-level rescue exception through Ruby 2.6" do
    source = "begin; rescue yield; end"
    Syntrix.supported_versions.each do |version|
      result = Syntrix.check(source, ruby: version)
      if version < "2.7"
        expect(result).to be_valid
      else
        expect(result.verdict).to eq(:invalid)
        expect(result.diagnostics.first.message).to eq("Invalid yield")
      end
    end
  end

  it "reports ... in lambda parameters as a parser error from Ruby 3.4" do
    source = "->(a, ...) {}"
    expect(Syntrix.check(source, ruby: "3.3").diagnostics.map(&:message)).to eq(['Unexpected "..." in Ruby 3.3.14'])
    %w[3.4 4.0 4.1].each do |version|
      diagnostics = Syntrix.check(source, ruby: version).diagnostics
      expect(diagnostics.map { |diagnostic| [diagnostic.message, diagnostic.range] }).to eq([["unexpected ... in lambda argument", 6...9]])
    end
  end

  it "names the block in nested numbered parameter errors from Ruby 4.0" do
    source = "[1].map { _1; [2].map { _1 } }"
    expect(Syntrix.check(source, ruby: "3.4", path: "a.rb").diagnostics.map(&:message))
      .to eq(["numbered parameter is already used in\na.rb:1: outer block here"])
    expect(Syntrix.check(source, ruby: "4.0", path: "a.rb").diagnostics.map(&:message))
      .to eq(["numbered parameter is already used in outer block\na.rb:1: numbered parameter is already used here"])
  end

  it "checks the last statement of a singleton receiver from Ruby 3.3" do
    %w[1 [1] /x/ "#{b}" :"#{b}" (b;1) begin;1;end].each do |last|
      source = "def ((a; #{last})).foo; end"
      expect(Syntrix.check(source, ruby: "3.2")).to be_valid, source
      expect(Syntrix.check(source, ruby: "3.3").diagnostics.map(&:message)).to eq(["can't define singleton method for literals"]), source
    end
    expect(Syntrix.check("def ((1; a)).foo; end", ruby: "3.3")).to be_valid
  end

  it "leaves compile errors in a branch a static condition never takes from Ruby 3.3" do
    retry_in_block = "begin; rescue; f { retry }; end"
    {
      "if false; #{retry_in_block}; end" => %w[3.3 3.4 4.0],
      "if 1; else; #{retry_in_block}; end" => %w[3.3 3.4 4.0],
      "(#{retry_in_block}) unless a || true" => %w[3.3 3.4 4.0],
      "(1; false) ? (#{retry_in_block}) : 1" => %w[3.3 3.4 4.0],
      "if (nil); #{retry_in_block}; end" => %w[3.4 4.0],
      "if ((nil)); #{retry_in_block}; end" => [],
      "if a && true; #{retry_in_block}; end" => [],
      "if false; f { yield }; end" => []
    }.each do |source, valid_versions|
      %w[3.2 3.3 3.4 4.0].each do |version|
        expect(Syntrix.check(source, ruby: version).valid?).to be(valid_versions.include?(version)), "#{source} on #{version}"
      end
    end
  end

  it "reads a range in a singleton receiver as an expression" do
    %w[2.7 3.3 3.4 4.0].each do |version|
      expect(Syntrix.check("def (1..).foo; end", ruby: version)).to be_valid, version
      expect(Syntrix.check("def (..1).foo; end", ruby: version)).to be_valid, version
    end
    expect(Syntrix.check("def (1...).foo(...); bar(...); end", ruby: "3.3")).not_to be_valid
    expect(Syntrix.check("def (1...).foo(...); bar(...); end", ruby: "3.4")).to be_valid
  end

  it "drops leading literal statements of a singleton receiver before Ruby 3.3" do
    { "1; 1" => false, "nil; self; 1" => false, "1; 1; a" => true, "[]; 1" => true, "%w[a]; 1" => true,
      "\"\#{a}\"; 1" => true, ":a; \"b\"" => false, "; 1" => true }.each do |statements, valid|
      source = "def ((#{statements})).foo; end"
      expect(Syntrix.check(source, ruby: "3.2").valid?).to be(valid), source
    end
  end

  it "keeps a block's numbered parameter as an outer one after a method in Ruby 3.2" do
    {
      "proc { _1; def f; end; _1 }" => false,
      "proc { proc { _1; def f; end }; _1 }" => false,
      "proc { _1; def f; end }; proc { _1 }" => false,
      "proc { _1; def f; end; proc { 1 }; _1 }" => true,
      "proc { proc { _1 }; def f; end; _1 }" => true,
      "def m; proc { _1; def f; end }; end; proc { _1 }" => true
    }.each do |source, valid|
      expect(Syntrix.check(source, ruby: "3.2").valid?).to be(valid), source
    end
    expect(Syntrix.check("proc { _1; def f; end; _1 }", ruby: "3.3")).to be_valid
  end

  it "words variable name errors as CRuby does, quoting with single quotes from Ruby 3.4" do
    expect(Syntrix.check("p @1", ruby: "3.3").diagnostics.map(&:message)).to eq(["`@1' is not allowed as an instance variable name"])
    expect(Syntrix.check("p @@", ruby: "3.4").diagnostics.map(&:message))
      .to eq(["'@@' without identifiers is not allowed as a class variable name"])
    expect(Syntrix.check("p $", ruby: "4.0").diagnostics.map(&:message))
      .to eq(["'$' without identifiers is not allowed as a global variable name"])
    expect(Syntrix.check("p 1 \x01", ruby: "3.3").diagnostics.map(&:message)).to eq(["Invalid char `\\x01' in expression"])
    expect(Syntrix.check("p 1 \x01", ruby: "3.4").diagnostics.map(&:message)).to eq(["Invalid char '\\x01' in expression"])
  end

  it "rejects global names that start with $0 when read or assigned before Ruby 3.3 and when lexed from Ruby 3.3" do
    expect(Syntrix.check("p $00", ruby: "3.2").diagnostics.map(&:message)).to eq(["identifier $00 is not valid to get"])
    expect(Syntrix.check("a, *$0a = 1", ruby: "3.2").diagnostics.map(&:message)).to eq(["identifier $0a is not valid to set"])
    expect(Syntrix.check(":$00; alias $a $00", ruby: "3.2")).to be_valid
    expect(Syntrix.check(":$00", ruby: "3.3").diagnostics.map(&:message)).to eq(["`$00' is not allowed as a global variable name"])
    expect(Syntrix.check("$0 = $0", ruby: "3.4")).to be_valid
  end

  it "rejects operator assignment to a back reference" do
    expect(Syntrix.check("$1 ||= 1", ruby: "2.5").diagnostics.map(&:message)).to eq(["Can't set variable $1"])
    expect(Syntrix.check("$& += f 1", ruby: "4.0").diagnostics.map(&:message)).to eq(["Can't set variable $&"])
  end

  it "reports a backslash at the end of a literal as an unterminated literal" do
    { "p '\\" => "unterminated string meets end of file", "p %w[\\" => "unterminated list meets end of file",
      "p /\\" => "unterminated regexp meets end of file",
      "x = <<A\n\\" => %(can't find string "A" anywhere before EOF) }.each do |source, message|
      expect(Syntrix.check(source, ruby: "3.4").diagnostics.map(&:message)).to eq([message]), source
    end
  end
end
