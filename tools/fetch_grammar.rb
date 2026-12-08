# frozen_string_literal: true

require "digest"
require "fileutils"
require "tmpdir"
require "yaml"
require_relative "prepare_grammar"

version, tag = ARGV
abort "Usage: ruby tools/fetch_grammar.rb VERSION TAG" unless ARGV.size == 2 &&
  version.match?(GrammarPreparation::VERSION) && ["v#{version}", "v#{version.tr(".", "_")}"].include?(tag)

repository = ENV.fetch("SYNTRIX_RUBY_REPO", "https://github.com/ruby/ruby.git")
destination = File.expand_path("../grammars/#{version}", __dir__)
files = %w[parse.y compile.c defs/keywords COPYING BSDL]

Dir.mktmpdir("syntrix-grammar") do |checkout|
  system("git", "clone", "--quiet", "--depth", "1", "--branch", tag, "--filter=blob:none",
    "--sparse", "--no-local", "--", repository, checkout, exception: true)
  system("git", "-C", checkout, "sparse-checkout", "set", "--no-cone",
    *files.map { |path| "/#{path}" }, exception: true)
  commit = IO.popen(["git", "-C", checkout, "rev-parse", "HEAD"], &:read).strip
  abort "Could not resolve #{tag}" unless $?.success?

  files.each do |name|
    path = File.join(destination, name)
    FileUtils.mkdir_p(File.dirname(path))
    FileUtils.cp(File.join(checkout, name), path)
  end
  File.write(File.join(destination, "SOURCE.yml"), YAML.dump(
    "tag" => tag, "commit" => commit,
    "sha256" => Digest::SHA256.file(File.join(destination, "parse.y")).hexdigest,
    "compile_sha256" => Digest::SHA256.file(File.join(destination, "compile.c")).hexdigest,
    "keywords_sha256" => Digest::SHA256.file(File.join(destination, "defs/keywords")).hexdigest
  ))
end
