# frozen_string_literal: true

RSpec.describe Syntrix::Actions do
  it "dispatches at least one bundled grammar rule to every handler" do
    used = Syntrix::Targets::GRAMMARS.values.flat_map do |version|
      table = Syntrix::Table.fetch(version)
      table.rule_keys.zip(table.rule_parents).map do |signature, parent|
        parent ? described_class.handler(described_class::MIDRULES, parent) : described_class.handler(described_class::REDUCTIONS, signature)
      end
    end

    expect(described_class::REDUCTIONS.keys - used).to be_empty
    expect(described_class::MIDRULES.keys - used).to be_empty
  end
end
