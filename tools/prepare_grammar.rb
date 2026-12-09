# frozen_string_literal: true

require "digest"
require "yaml"

module GrammarPreparation
  VERSION = /\A\d+\.\d+\.\d+(?:-(?:preview|rc)\d+)?\z/

  def self.prepare(source)
    changes = []
    prepared = source.each_line.with_index(1).map do |line, number|
      replacement = case line
                    when /\A%token\b/ then line.gsub(/\bRUBY_TOKEN\(\w+\)[ \t]*/, "")
                    when /\A%pure-parser\b/ then line.sub("%pure-parser", "%define api.pure")
                    else line
                    end
      if replacement != line
        changes << { "line" => number, "original" => line.chomp, "prepared" => replacement.chomp }
      end
      replacement
    end.join
    [prepared, changes]
  end
end

if $PROGRAM_NAME == __FILE__
  version = ARGV.fetch(0)
  abort "Usage: ruby tools/prepare_grammar.rb VERSION" unless ARGV.size == 1 && version.match?(GrammarPreparation::VERSION)

  directory = File.expand_path("../grammars/#{version}", __dir__)
  body, changes = GrammarPreparation.prepare(File.binread(File.join(directory, "parse.y")))
  File.binwrite(File.join(directory, "parse.prepared.y"), body)
  path = File.join(directory, "SOURCE.yml")
  source = YAML.safe_load_file(path)
  source["prepared_sha256"] = Digest::SHA256.hexdigest(body)
  source["preprocessing"] = changes
  File.write(path, YAML.dump(source))
end
