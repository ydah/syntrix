# frozen_string_literal: true

require_relative "lib/syntrix/version"

Gem::Specification.new do |spec|
  spec.name = "syntrix"
  spec.version = Syntrix::VERSION
  spec.authors = ["Yudai Takada"]
  spec.email = ["t.yudai92@gmail.com"]
  spec.summary = "Check whether Ruby source parses on older Ruby versions"
  spec.homepage = "https://github.com/ydah/syntrix"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.3"
  spec.metadata["source_code_uri"] = spec.homepage
  spec.metadata["changelog_uri"] = "#{spec.homepage}/blob/main/CHANGELOG.md"
  spec.files = Dir.chdir(__dir__) do
    Dir["lib/**/*.rb", "data/tables/*", "exe/syntrix", "README.md", "LICENSE.txt", "CHANGELOG.md"].sort
  end
  spec.bindir = "exe"
  spec.executables = ["syntrix"]
  spec.require_paths = ["lib"]

  spec.add_dependency "prism", ">= 1.7", "< 3"
end
