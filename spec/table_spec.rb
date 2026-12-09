# frozen_string_literal: true

require "tempfile"

RSpec.describe Syntrix::Table do
  it "loads grammar signatures in rule number order" do
    table = described_class.fetch("3.2.11")

    expect(table.rule_keys.take(4)).to eq([
      '$accept: program END_OF_INPUT', '$@: ', 'program: $@ top_compstmt', 'top_compstmt: top_stmts opt_terms'
    ])
    expect(table.rule_lines.take(4)).to eq([1588, 1588, 1588, 1614])
    expect(table.rule_parents[1]).to eq('program: $@ top_compstmt')
    expect(table.rule_positions[1]).to eq(0)
    expect(table.rule_keys.size).to eq(table.rule_lhs.size - 1)
    expect(Ractor.shareable?(table)).to be(true)
  end

  it "reads the preview grammar with a version suffix" do
    table = described_class.fetch("4.1.0-preview2")
    expect(table.rule_keys.size).to eq(859)
  end

  it "rejects a table with missing rule metadata" do
    fixture = File.binread(File.join(__dir__, "fixtures/calc.txt"))
    Tempfile.create("syntrix-table") do |file|
      file.write(fixture.sub(/\Arule\t.*\n|\nrule\t[^\n]*\n/, "\n"))
      file.flush

      expect { described_class.read(file.path) }.to raise_error(Syntrix::Error, /Expected \d+ rules/)
    end
  end
end
