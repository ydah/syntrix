# frozen_string_literal: true

require_relative "../tools/trace_diff"

RSpec.describe TraceDiff do
  it "ignores source line labels and an EOF error's optional span" do
    oracle = ["state\tNONE\tBEG\tparse.y:1\n", "error\t\"end-of-input\"\n"]
    native = ["state\tNONE\tBEG\tparse.y:2", "error\t\"end-of-input\"\t1.2-1.2"]

    expect(described_class.first_difference(oracle, native)).to be_nil
  end

  it "reports changed spans and events on both sides of the first difference" do
    oracle = ["shift\t'a'\t1.0-1.1", "reduce\titem\t1.0-1.1", "shift\t'b'\t1.1-1.2"]
    native = [oracle[0], "reduce\titem\t1.0-1.2"]
    difference = described_class.first_difference(oracle, native)

    expect(difference).to eq(1)
    expect(described_class.describe(oracle, native, difference)).to include(
      "> 2 CRuby   reduce\titem\t1.0-1.1", "> 2 Syntrix reduce\titem\t1.0-1.2", "3 Syntrix (end of trace)"
    )
  end
end
