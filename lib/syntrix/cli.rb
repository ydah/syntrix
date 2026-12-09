# frozen_string_literal: true

require "optparse"
require_relative "../syntrix"

module Syntrix
  module CLI
    USAGE = <<~TEXT
      Usage
        syntrix check --ruby VERSION [--format text|json] FILE...
        syntrix minimum-version FILE...
        syntrix versions
    TEXT

    JSON_ESCAPES = {
      '"' => '\\"', "\\" => "\\\\", "\b" => "\\b", "\f" => "\\f", "\n" => "\\n", "\r" => "\\r", "\t" => "\\t"
    }.freeze

    def self.run(arguments, out: $stdout, err: $stderr)
      command, *files = arguments
      case command
      when "versions"
        raise OptionParser::InvalidArgument, "versions takes no arguments" unless files.empty?

        out.puts Syntrix.supported_versions
        0
      when "check"
        check(files, out)
      when "minimum-version"
        minimum_version(files, out)
      when "-h", "--help"
        out.puts USAGE
        0
      else
        raise OptionParser::InvalidArgument, "expected check, minimum-version, or versions"
      end
    rescue OptionParser::ParseError, UnsupportedVersion, SystemCallError => error
      err.puts error.message, USAGE
      64
    end

    def self.check(files, out)
      version = nil
      format = "text"
      OptionParser.new do |options|
        options.on("--ruby VERSION") { |value| version = value }
        options.on("--format FORMAT", %w[text json]) { |value| format = value }
      end.parse!(files)
      raise OptionParser::MissingArgument, "--ruby" unless version
      raise OptionParser::MissingArgument, "FILE" if files.empty?

      entries = files.map do |path|
        [path, Syntrix.check(File.binread(path), ruby: version, path: path)]
      end
      if format == "json"
        out.puts json(entries.map { |path, result| serialize(path, result) })
      else
        entries.each do |path, result|
          out.puts "#{path}: #{result.verdict}"
          result.diagnostics.each do |diagnostic|
            expected = diagnostic.expected_names.empty? ? "" : " (expected #{diagnostic.expected_names.uniq.join(", ")})"
            out.puts "#{path}:#{diagnostic.line}:#{diagnostic.column}: #{diagnostic.code} #{diagnostic.message}#{expected}"
          end
        end
      end

      entries.map { |_, result| { valid: 0, invalid: 1, inconclusive: 2 }.fetch(result.verdict) }.max
    end

    def self.minimum_version(files, out)
      OptionParser.new.parse!(files)
      raise OptionParser::MissingArgument, "FILE" if files.empty?

      entries = files.map { |file| [file, Syntrix.minimum_version(File.binread(file))] }
      entries.each { |path, version| out.puts "#{path}: #{version || "no supported version"}" }
      entries.all? { |_, version| version } ? 0 : 1
    end

    def self.serialize(path, result)
      { path: path, verdict: result.verdict, diagnostics: result.diagnostics.map do |diagnostic|
        diagnostic.to_h.merge(range: [diagnostic.range.begin, diagnostic.range.end])
      end }
    end

    # Writes the same compact JSON as JSON.generate for the values that serialize returns.
    def self.json(value)
      case value
      when Hash then "{#{value.map { |key, item| "#{json(key.to_s)}:#{json(item)}" }.join(",")}}"
      when Array then "[#{value.map { |item| json(item) }.join(",")}]"
      when String, Symbol
        string = value.to_s
        string = string.encoding == Encoding::BINARY ? string.dup.force_encoding(Encoding::UTF_8) : string.encode(Encoding::UTF_8)
        raise EncodingError, "#{string.dump} is not valid UTF-8" unless string.valid_encoding?

        %("#{string.gsub(/["\\\x00-\x1f]/) { |char| JSON_ESCAPES[char] || format("\\u%04x", char.ord) }}")
      when Integer, true, false then value.to_s
      when nil then "null"
      else raise TypeError, "#{value.class} cannot be written as JSON"
      end
    end
  end
end
