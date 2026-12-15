# frozen_string_literal: true

RSpec.describe "Syntrix.parse" do
  it "reports parser tokens and nested declarations in byte coordinates across targets" do
    body = "class C < Base; class << self; end; end"
    outer = "module M\n  #{body}\nend"
    code = "# 字\n#{outer}\n"
    source = "#{code}__END__\nclass Ignored"
    Syntrix.supported_versions.each do |version|
      result = Syntrix.parse(source, ruby: version)
      expect(result).to be_valid
      expect(result.declarations.map { |d| [d.kind, d.location.slice] }).to eq([
        [:module, outer], [:class, body], [:singleton_class, "class << self; end"]
      ])
      first = result.tokens.first
      expect(first.symbol).to eq("keyword_module")
      expect(first.location.start_line).to eq(2)
      expect(first.location.start_offset).to eq("# 字\n".bytesize)
      expect(first.location.end_offset).to eq("# 字\nmodule".bytesize)
      expect(result.tokens.last.symbol).to eq("END_OF_INPUT")
      expect(result.tokens.last.location.start_offset).to eq(code.bytesize)
      expect(result.tokens).to be_frozen
      expect(result.declarations).to be_frozen
    end
  end

  it "distinguishes heredoc contents from declarations and the data marker" do
    source = "s = <<TEXT\nclass Fake\n__END__\nTEXT\n"
    result = Syntrix.parse(source, ruby: "4.0")
    expect(result).to be_valid
    expect(result.declarations).to be_empty
    expect(result.tokens.last.location.start_offset).to eq(source.bytesize)
    expect(Syntrix.parse("", ruby: "4.0").tokens.map(&:symbol)).to eq(["END_OF_INPUT"])
  end

  it "returns check diagnostics and withholds partial results on errors" do
    ["class A; end; )", '"open', "break", "def f(&) = g(&)", "f { _1; g { _2 } }", "[1].map { it }"].each do |source|
      options = {ruby: "3.3", path: "test.rb"}
      result = Syntrix.parse(source, **options)
      check = Syntrix.check(source, **options)
      expect(result.verdict).to eq(check.verdict)
      expect(result.diagnostics).to eq(check.diagnostics)
      expect(result.tokens.empty?).to eq(!check.valid?)
      expect(result.declarations).to be_empty
    end
    expect { Syntrix.parse("", ruby: "unknown") }.to raise_error(Syntrix::UnsupportedVersion)
  end
end
