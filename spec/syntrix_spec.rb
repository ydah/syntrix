# frozen_string_literal: true

RSpec.describe Syntrix do
  it "checks legacy Ruby syntax" do
    expect(described_class).to respond_to(:check)
    expect(described_class.check("x = 1", ruby: "2.5")).to be_valid
    expect(described_class.check("def f = 1", ruby: "2.7").verdict).to eq(:invalid)
  end

  it "reports the byte range of an anonymous block parameter" do
    source = "é = 1\ndef forward(&)\n  listen(&)\nend"
    diagnostic = described_class.check(source, ruby: "3.0").diagnostics.first
    expect(diagnostic.feature).to eq(:anonymous_block_parameter)
    expect(source.byteslice(diagnostic.range)).to eq("&")
    expect([diagnostic.line, diagnostic.column]).to eq([2, 12])
    expect(diagnostic.expected).to include("tIDENTIFIER")
    expect(diagnostic.expected_names).to include('"local variable or method"')
  end

  it "explains a feature whose rejected token comes after a line break or comment" do
    ["x = 1..\n", "def f\n  1..\nend\n", "f(1.. # open\n)"].each do |source|
      diagnostic = described_class.check(source, ruby: "2.5").diagnostics.first
      expect(diagnostic.feature).to eq(:endless_range), source
      expect(source.byteslice(diagnostic.range)).to eq(".."), source
    end
  end

  it "rejects invalid multibyte characters in instance, class, and global variable names" do
    ["@\xff1", "@@\xff1", "$\xc3"].each do |source|
      result = described_class.check(source.b, ruby: "3.3")
      expect(result.verdict).to eq(:invalid)
      expect(result.diagnostics.first.message).to eq("invalid multibyte char (UTF-8)")
    end
  end

  it "accepts explicit patches only for bundled legacy tables" do
    expect(described_class.check("1", ruby: "2.5.9")).to be_valid
    expect { described_class.check("1", ruby: "2.5.0") }.to raise_error(Syntrix::UnsupportedVersion)
    expect(described_class.check("1", ruby: "3.4.1")).to be_valid
    expect(described_class.check("1", ruby: "4.1.0-preview2")).to be_valid
  end

  it "checks modern syntax and keeps compatibility warnings nonfatal" do
    expect(described_class.check("def f(&) = g(&)", ruby: "3.3")).to be_valid
    result = described_class.check("[1].map { it }", ruby: "3.3")
    expect(result).to be_valid
    expect(result.diagnostics.map(&:code)).to eq(["SX-W001"])
    expect(described_class.check("[1].map { it }", ruby: "3.4").diagnostics).to be_empty
  end

  { "*" => "3.2", "**" => "3.2", "&" => "3.1" }.each do |operator, since|
    it "accepts #{operator} forwarding with a redeclaration in Ruby #{since}" do
      source = "def f(#{operator}); foo { |#{operator}| g(#{operator}) }; end"
      expect(described_class.check(source, ruby: since)).to be_valid
      expect(described_class.check(source, ruby: "3.2")).to be_valid
      expect(described_class.check(source, ruby: "3.0")).not_to be_valid
      expect(described_class.check(source, ruby: "3.3")).not_to be_valid
    end

    it "rejects #{operator} forwarding without a method parameter" do
      source = "def f; foo { |#{operator}| g(#{operator}) }; end"
      expect(described_class.check(source, ruby: "3.2")).not_to be_valid
    end
  end

  it "finds the earliest accepting target" do
    expect(described_class.minimum_version("def f(*) = g(*)")).to eq("3.2")
    expect(described_class.minimum_version("def")).to be_nil
  end

  it "recognizes division after the local introduced by a compound assignment" do
    expect(described_class.check("total -= total /2", ruby: "2.6")).to be_valid
    expect(described_class.check("def f; total **= total /2/3; end", ruby: "2.6")).to be_valid
  end

  it "preserves regexp arguments when the compound assignment does not introduce the receiver name" do
    expect(described_class.check("obj.total -= total /two/", ruby: "2.6")).to be_valid
    expect(described_class.check("total -= other /two/", ruby: "2.6")).to be_valid
    expect(described_class.check("total -= total /two/", ruby: "2.6").verdict).to eq(:invalid)
  end

  it "matches parse.y for compound assignment operands on modern Ruby" do
    %w[3.3 3.4 4.0 4.1].each do |version|
      expect(described_class.check("total -= total /2", ruby: version)).to be_valid
      expect(described_class.check("total -= total /two/", ruby: version).verdict).to eq(:invalid)
    end
  end
end

RSpec.describe "legacy token normalization" do
  it "recognizes grouping at the start of an interpolated expression" do
    source = 'puts "#{(value || fallback).to_s}"'
    expect(Syntrix.check(source, ruby: "2.5")).to be_valid
  end

  it "returns immutable diagnostics and shareable tables" do
    result = Syntrix.check("def f(&) = g(&)", ruby: "3.0")
    expect(result.diagnostics.first.expected).to be_frozen
    expect(result.diagnostics.first.message).to be_frozen
    expect(Ractor.shareable?(Syntrix::Table.fetch("3.0.7"))).to be(true)
  end
end
