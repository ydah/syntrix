# frozen_string_literal: true

require "json"
require "yaml"
require_relative "../lib/syntrix"

available = Syntrix::Targets::GRAMMARS.keys
if ARGV == ["--versions"]
  puts available
  exit
end

root, results = ARGV
abort "Usage: ruby tools/compare_oracle.rb CORPUS RESULTS | --versions" unless ARGV.size == 2

versions = ENV["SYNTRIX_ORACLE_VERSIONS"]&.split(",", -1) || available
if versions.empty? || versions.uniq != versions || (versions - available).any?
  abort "SYNTRIX_ORACLE_VERSIONS must contain distinct series from #{available.join(", ")}"
end

paths = JSON.parse(File.read(File.join(root, "manifest.json")))
abort "Corpus files do not match the manifest" unless paths == Dir.glob("**/*.rb", base: root).sort
known = YAML.safe_load_file(File.join(__dir__, "../known_divergences.yml"))
entries = {}
known.each do |entry|
  key = entry.values_at("version", "path")
  unless key.all? { |value| value.is_a?(String) && !value.empty? } &&
         %w[OK NG].include?(entry["oracle"]) && %w[valid invalid inconclusive].include?(entry["syntrix"]) &&
         entry["reason"].is_a?(String) && !entry["reason"].strip.empty? &&
         entry["issue"].is_a?(String) && entry["issue"].match?(%r{\Ahttps://\S+\z})
    abort "Invalid known divergence: #{entry.inspect}"
  end
  abort "Duplicate known divergence: #{key.join(" ")}" if entries.key?(key)

  entries[key] = entry
end

failed = false
versions.each do |version|
  file = File.join(results, "#{version}.tsv")
  rows = File.readlines(file, chomp: true).map { |row| row.split("\t", 3) }
  unless rows.map(&:first) == paths && rows.all? { |_, verdict| %w[OK NG].include?(verdict) }
    abort "#{file} must report exactly one verdict per corpus file"
  end

  mismatches = 0
  rows.each do |path, oracle, message|
    result = Syntrix.check(File.binread(File.join(root, path)), ruby: version, path: path)
    verdict = result.verdict.to_s
    key = [version, path]
    entry = entries.delete(key)
    if (oracle == "OK" && verdict == "valid") || (oracle == "NG" && verdict == "invalid")
      if entry
        warn "Ruby #{version} #{path}: divergence no longer reproduces"
        failed = true
      end
      next
    end

    mismatches += 1
    next if entry && entry.values_at("oracle", "syntrix") == [oracle, verdict]

    failed = true
    details = result.diagnostics.first
    warn "#{version}\t#{path}\t#{oracle}\t#{verdict}\t#{message}\t#{details&.code}\t#{details&.message}"
  end
  puts "Ruby #{version}: #{paths.size} files, #{mismatches} divergences"
end

entries.each_key do |version, path|
  next unless versions.include?(version)

  warn "Ruby #{version} #{path}: known divergence is missing from the corpus"
  failed = true
end
exit(failed ? 1 : 0)
