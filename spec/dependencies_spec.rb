# frozen_string_literal: true

require "open3"
require "rbconfig"

RSpec.describe "Runtime dependencies" do
  it "checks sources and writes JSON without loading json" do
    script = <<~RUBY
      require "stringio"
      require "syntrix"
      require "syntrix/cli"
      raise "unexpected verdict" unless Syntrix.minimum_version("def f(&) = g(&)") == "3.1"
      out = StringIO.new
      Syntrix::CLI.run(["check", "--ruby", "2.5", "--format", "json", #{__FILE__.dump}], out: out)
      raise "missing output" unless out.string.start_with?("[{")
      print $LOADED_FEATURES.grep(%r{/json(?:[./]|\\z)}).inspect, " ", defined?(::JSON).inspect
    RUBY
    output, status = Open3.capture2(RbConfig.ruby, "-I", File.expand_path("../lib", __dir__), "-e", script)
    expect(status).to be_success
    expect(output).to eq("[] nil")
  end
end
