# frozen_string_literal: true

require "json"
require "stringio"
require "tempfile"
require "syntrix/cli"

RSpec.describe Syntrix::CLI do
  let(:out) { StringIO.new }
  let(:err) { StringIO.new }

  def run_cli(*arguments)
    described_class.run(arguments, out: out, err: err)
  end

  def with_source(source)
    Tempfile.create(["syntrix", ".rb"]) do |file|
      file.write(source)
      file.flush
      yield file.path
    end
  end

  it "lists the supported targets" do
    expect(run_cli("versions")).to eq(0)
    expect(out.string.lines.map(&:chomp)).to eq(Syntrix.supported_versions)
  end

  it "returns invalid and reports byte ranges in JSON" do
    with_source("def f(&) = g(&)") do |path|
      expect(run_cli("check", "--ruby", "3.0", "--format", "json", path)).to eq(1)
      result = JSON.parse(out.string).first
      expect(result).to include("path" => path, "verdict" => "invalid")
      expect(result["diagnostics"].first.fetch("expected_names")).to include('"local variable or method"')
      expect(result["diagnostics"].first).to include(
        "feature" => "anonymous_block_parameter", "range" => [6, 7], "severity" => "error"
      )
    end
  end

  it "writes the same JSON as JSON.generate" do
    controls = (0..0x1f).map(&:chr).join
    value = [
      { path: "dir/\"quoted\" \\ file.rb", verdict: :invalid, valid: true, missing: false },
      [controls, "\u007f/\u2028\u00e9\u{1f600}", "plain".encode(Encoding::US_ASCII)],
      { "nested" => [nil, 0, -1, 2**64, [], {}], feature: nil, since: "3.1" }
    ]
    expect(described_class.json(value)).to eq(JSON.generate(value))
  end

  it "writes binary strings that hold UTF-8 as UTF-8 JSON" do
    expect(described_class.json(["caf\u00e9".b])).to eq(%(["caf\u00e9"]))
  end

  it "rejects strings that are not valid UTF-8 in JSON" do
    expect { described_class.json(["\xFF".b]) }.to raise_error(EncodingError)
    expect { described_class.json(["\xFF".dup.force_encoding(Encoding::UTF_8)]) }.to raise_error(EncodingError)
  end

  it "prints the grammar's display names in text diagnostics" do
    with_source("def f(&) = g(&)") do |path|
      expect(run_cli("check", "--ruby", "3.0", path)).to eq(1)
      expect(out.string).to include('expected "local variable or method"')
    end
  end

  it "prints the earliest valid target" do
    with_source("def f(*) = g(*)") do |path|
      expect(run_cli("minimum-version", path)).to eq(0)
      expect(out.string).to eq("#{path}: 3.2\n")
    end
  end

  it "returns an inconclusive exit code when a check cannot finish" do
    with_source("1") do |path|
      result = Syntrix::Result.new(verdict: :inconclusive, diagnostics: [])
      allow(Syntrix).to receive(:check).with("1", ruby: "2.5", path: path).and_return(result)
      expect(run_cli("check", "--ruby", "2.5", path)).to eq(2)
    end
  end

  it "reports a usage error without opening any files when no target is given" do
    expect(run_cli("check", "not-a-file.rb")).to eq(64)
    expect(err.string).to include("--ruby")
  end
end
