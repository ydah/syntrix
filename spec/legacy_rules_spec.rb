# frozen_string_literal: true

RSpec.describe "legacy syntax rules" do
  it "accepts a binary operator in an endless method in Ruby 3.0" do
    source = "def sum = 1 + 2"
    expect(Syntrix.check(source, ruby: "3.0")).to be_valid
    expect(Syntrix.minimum_version(source)).to eq("3.0")
  end

  it "accepts a setter assignment in an endless method in Ruby 3.0" do
    expect(Syntrix.check("def set = self.value = 1", ruby: "3.0")).to be_valid
  end

  it "requires Ruby 3.1 for an explicit operator method called as a command" do
    source = "def sum = self.+ 2"
    result = Syntrix.check(source, ruby: "3.0")
    expect(result.verdict).to eq(:invalid)
    expect(result.diagnostics.map(&:feature)).to include(:endless_command)
    expect(Syntrix.check(source, ruby: "3.1")).to be_valid
  end

  it "checks a method chain that exceeds the Ruby call stack" do
    source = "value" + ".foo" * 5_000
    expect(Syntrix.check(source, ruby: "3.2")).to be_valid
  end

  it "checks an array value with deeply chained elsif branches" do
    source = "def f; [(if c; 1;" + "elsif c; 1;" * 10_000 + "else; 1; end)]; end"
    expect(Syntrix.check(source, ruby: "2.5")).to be_valid
  end

  it "reports numbered parameter warnings in visit order within block scope" do
    source = "items.map { _1; def helper; _9; end; _2 }; _8; items.map { _3 }"
    result = Syntrix.check(source, ruby: "2.6")
    expect(result).to be_valid
    expect(result.diagnostics.map { |diagnostic| source.byteslice(diagnostic.range) }).to eq(%w[_1 _2 _3])
  end

  {
    "array element" => "[%s]",
    "splatted array element" => "[*%s]",
    "hash key" => "{%s => 0}",
    "hash value" => "{key: %s}",
    "splatted hash entry" => "{**%s}"
  }.each do |position, template|
    it "rejects a conditional return in the #{position} on Ruby 2.5" do
      expression = template % "(if c; 1; else; return; end)"
      source = "def f; #{expression}; end"
      result = Syntrix.check(source, ruby: "2.5")
      expect(result.verdict).to eq(:invalid)
      expect(result.diagnostics.map(&:feature)).to include(:conditional_exit_value)
      expect(Syntrix.check(source, ruby: "2.6")).to be_valid
    end
  end

  it "rejects a return in an if without else used as a value before Ruby 2.7" do
    ["def f; g(if c; return; end); end", "def f; [(return if c)]; end"].each do |source|
      %w[2.5 2.6].each do |version|
        result = Syntrix.check(source, ruby: version)
        expect(result.verdict).to eq(:invalid), "#{version}: #{source}"
        expect(result.diagnostics.map(&:feature)).to eq([:missing_branch_exit_value]), "#{version}: #{source}"
      end
      expect(Syntrix.check(source, ruby: "2.7")).to be_valid
    end
    expect(Syntrix.check("def f; g(if c; return; else; return; end); end", ruby: "2.6").diagnostics.map(&:feature)).to eq([nil])
  end

  it "diagnoses an invalid chain across a comment with invalid UTF-8" do
    source = "object\n  # invalid \xff\n  .to_s\n"
    %w[2.5 2.6].each do |version|
      result = Syntrix.check(source, ruby: version)
      expect(result.verdict).to eq(:invalid)
      expect(result.diagnostics.map(&:feature)).to include(:comment_in_method_chain)
    end
  end
end
