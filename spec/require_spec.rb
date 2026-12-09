# frozen_string_literal: true

require "open3"
require "rbconfig"

RSpec.describe "Library files" do
  lib = File.expand_path("../lib", __dir__)

  Dir.glob("**/*.rb", base: lib).sort.each do |path|
    it "loads #{path} on its own without warnings" do
      output, status = Open3.capture2e(RbConfig.ruby, "-w", "-e", "require ARGV[0]", File.join(lib, path))
      expect([output, status.success?]).to eq(["", true])
    end
  end
end
