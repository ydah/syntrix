# frozen_string_literal: true

require "fileutils"

module ErrorInventory
  PARSER_CALLS = %w[yyerror0 yyerror1 compile_error parser_yyerror yyerror].freeze
  COMPILER_CALLS = %w[COMPILE_ERROR].freeze
  C_TOKEN = %r{
    (?<ignored>/\*.*?\*/|//[^\n]*|\\\n)
    | "(?:\\.|[^"\\])*"
    | '(?:\\.|[^'\\])*'
    | [a-zA-Z_]\w*
    | \S
  }mx

  def self.rows(source, file)
    names = file == "parse.y" ? PARSER_CALLS : COMPILER_CALLS
    tokens = []
    position = 0
    line = 1
    bytes = source.b
    bytes.scan(C_TOKEN) do
      match = Regexp.last_match
      line += bytes.byteslice(position...match.begin(0)).count("\n")
      tokens << [match[0], line] unless match[:ignored]
      line += match[0].count("\n")
      position = match.end(0)
    end

    tokens.each_index.filter_map do |index|
      name, line = tokens[index]
      next unless names.include?(name) && tokens.dig(index + 1, 0) == "("

      literal = message(tokens, index + 2)
      [file, line, name, literal] if literal
    end
  end

  def self.message(tokens, index)
    depth = 0
    while (token = tokens.dig(index, 0))
      if token == "("
        depth += 1
      elsif token == ")"
        return if depth.zero?

        depth -= 1
      elsif depth.zero? && token.start_with?('"')
        parts = [token]
        while (part = tokens.dig(index += 1, 0)) && (part.start_with?('"') || part.match?(/\APRI\w+\z/))
          parts << part
        end
        return parts.join(" ")
      end
      index += 1
    end
  end
  private_class_method :message
end

if $PROGRAM_NAME == __FILE__
  version = ARGV.first
  abort "Usage: ruby tools/inventory_errors.rb VERSION" unless ARGV.size == 1 && /\A\d+\.\d+\.\d+(?:-preview\d+)?\z/.match?(version)

  root = File.expand_path("..", __dir__)
  directory = File.join(root, "docs/inventory")
  rows = %w[parse.y compile.c].flat_map do |file|
    path = File.join(root, "grammars", version, file)
    ErrorInventory.rows(File.binread(path), file)
  end
  FileUtils.mkdir_p(directory)
  File.binwrite(File.join(directory, "errors-#{version}.tsv"), rows.map { |row|
    row.map { |value| value.to_s.gsub(/[\t\r\n]/) { |character| character.dump[1...-1] } }.join("\t")
  }.join("\n") << "\n")
end
