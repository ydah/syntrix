# frozen_string_literal: true

require "fileutils"
require "open3"
require_relative "normalize_trace"

module OracleTrace
  ENVIRONMENT = { "RUBYOPT" => nil, "RUBYLIB" => nil }.freeze
  VERSION = /\A\d+\.\d+\.\d+(?:-[a-z]+\d*)?\z/

  def self.parser_flags(version)
    major, minor = version.split(".").map(&:to_i)
    major > 3 || (major == 3 && minor >= 4) ? ["--parser=parse.y"] : []
  end

  def self.capture(ruby, version, path)
    stdout, stderr, status = Open3.capture3(
      ENVIRONMENT, ruby, "--disable-gems", *parser_flags(version), "-y", "-c", path, binmode: true
    )
    events = normalize(stdout)
    recovered = events.last&.start_with?("error\t")
    unless stdout.match?(/^Starting parse\r?$/) && ([0, 1].include?(status.exitstatus) || recovered)
      raise "CRuby #{version} did not produce a parser trace for #{path}: #{stderr.lines.first.to_s.strip}"
    end

    if !status.success? && !recovered
      events << ["error", stderr.lines.first.to_s.strip.tr("\t", " ")].join("\t")
    end
    events
  end

  def self.write(version, root, source_paths, oracle_root:, ruby:)
    actual, status = Open3.capture2(ENVIRONMENT, ruby, "--disable-gems", "-e",
      "puts RUBY_ENGINE, RUBY_VERSION, RUBY_DESCRIPTION")
    engine, release, description = actual.lines(chomp: true)
    exact_version = if version.include?("-")
      description&.include?(version)
    else
      release == version
    end
    unless status.success? && engine == "ruby" && exact_version
      raise "#{ruby} is not CRuby #{version}"
    end

    root = File.realpath(root)
    source_paths = Dir.glob("**/*.rb", base: root).sort if source_paths.empty?
    source_paths.each do |path|
      source = File.realpath(File.expand_path(path, root))
      relative = source.delete_prefix(root.end_with?("/") ? root : "#{root}/")
      raise "Source is outside the corpus: #{path}" if relative == source

      destination = File.join(oracle_root, "traces", version, "#{relative}.trace")
      events = capture(ruby, version, source)
      FileUtils.mkdir_p(File.dirname(destination))
      File.binwrite(destination, events.join("\n") << "\n")
    end
  end
end

if $PROGRAM_NAME == __FILE__
  version, root, *paths = ARGV
  abort "Usage: ruby tools/oracle_trace.rb VERSION CORPUS_ROOT [FILE...]" unless OracleTrace::VERSION.match?(version.to_s) && root

  oracle_root = ENV.fetch("ORACLE_ROOT", File.expand_path("~/syntrix-oracle"))
  ruby = ENV.fetch("ORACLE_RUBY", File.join(oracle_root, "ruby-#{version}", "bin", "ruby"))
  OracleTrace.write(version, root, paths, oracle_root: oracle_root, ruby: ruby)
end
