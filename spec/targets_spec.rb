# frozen_string_literal: true

RSpec.describe Syntrix::Targets do
  it "orders release series numerically" do
    expect(described_class.before?("3.9", "3.10")).to be(true)
    expect(described_class.before?("3.10", "3.9")).to be(false)
    expect(described_class.before?("3.4", "4.0.10")).to be(true)
    expect(described_class.before?("4.1.0-preview2", "4.0")).to be(false)
    expect(described_class.before?("3.3", "3.3.14")).to be(false)
  end
end
