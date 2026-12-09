# frozen_string_literal: true

require_relative "errors"

module Syntrix
  class Table
    DIRECTORY = File.expand_path("../../data/tables", __dir__).freeze
    FORMAT = "format\t3"
    FIELDS = %w[yyfinal yylast yyntokens yypact yydefact yypgoto yydefgoto yytable yycheck yyr1 yyr2].freeze
    SCALARS = %w[yyfinal yylast yyntokens yypact_ninf yytable_ninf].freeze
    ARRAYS = %w[yypact yydefact yypgoto yydefgoto yytable yycheck yyr1 yyr2].freeze
    attr_reader :final, :last, :ntokens, :pact, :default_actions, :pgoto, :defgoto,
      :actions, :checks, :rule_lhs, :rule_size, :terms, :symbols, :names,
      :rule_keys, :rule_lines, :rule_parents, :rule_positions

    LOCK = Mutex.new

    def self.path(version) = File.join(DIRECTORY, "ruby-#{version}.txt")

    def self.fetch(version)
      name = "Ruby_#{version.tr(".-", "_")}"
      return const_get(name, false) if const_defined?(name, false)

      if Ractor.current == Ractor.main
        LOCK.synchronize do
          const_defined?(name, false) ? const_get(name, false) : const_set(name, read(path(version)))
        end
      else
        tables = Ractor.current[:syntrix_tables] ||= {}
        tables[version] ||= read(path(version))
      end
    end

    # A table file is tab-separated UTF-8 with space-separated integer arrays.
    # Term and rule rows follow their grammar number, starting at zero.
    def self.read(path)
      lines = File.binread(path).force_encoding(Encoding::UTF_8).lines(chomp: true)
      raise Error, "Unsupported table format in #{path}" unless lines.shift == FORMAT

      data = { "terms" => {}, "names" => [], "rule_keys" => [], "rule_lines" => [],
        "rule_parents" => [], "rule_positions" => [] }
      lines.each do |line|
        key, value, detail = line.split("\t", 3)
        if key == "term" && value && detail && !data["terms"].key?(value)
          data["terms"][value] = data["names"].size
          data["names"] << detail
        elsif key == "rule" && value && detail
          parse_rule(data, value, detail)
        elsif SCALARS.include?(key) && value
          data[key] = Integer(value, 10)
        elsif ARRAYS.include?(key) && value
          data[key] = value.split(" ").map! { |entry| Integer(entry, 10) }
        elsif key != "ruby"
          raise Error, "Unexpected #{key.inspect} line in #{path}"
        end
      end
      missing = (SCALARS + ARRAYS).reject { |key| data.key?(key) }
      raise Error, "Missing #{missing.join(", ")} in #{path}" unless missing.empty?
      raise Error, "Expected #{data["yyntokens"]} terms in #{path}" unless data["names"].size == data["yyntokens"]
      rule_count = data["yyr1"].size - 1
      unless data["rule_keys"].size == rule_count && data["yyr2"].size == rule_count + 1
        raise Error, "Expected #{rule_count} rules in #{path}"
      end

      Ractor.make_shareable(new(data))
    rescue ArgumentError => error
      raise Error, "Malformed table #{path}: #{error.message}"
    end

    def self.parse_rule(data, signature, columns)
      row = columns.split("\t", -1)
      line, parent, position = row
      unless row.size == 1 || (row.size == 3 && !parent.empty?)
        raise ArgumentError, "invalid metadata for rule #{signature.inspect}"
      end

      data["rule_keys"] << signature
      data["rule_lines"] << Integer(line, 10)
      data["rule_parents"] << parent
      data["rule_positions"] << (Integer(position, 10) if position)
    end
    private_class_method :parse_rule

    def initialize(data)
      @final, @last, @ntokens, @pact, @default_actions, @pgoto, @defgoto, @actions,
        @checks, @rule_lhs, @rule_size = data.values_at(*FIELDS)
      unset = data.fetch("yypact_ninf")
      @pact.map! { |base| base unless base == unset }
      @default_actions.map! { |rule| -rule }
      error = data.fetch("yytable_ninf")
      @actions.map! { |action| action == error ? nil : action }
      @rule_lhs.map! { |lhs| lhs - @ntokens }
      @terms = data.fetch("terms")
      @symbols = @terms.invert.values_at(*(0...@ntokens))
      @names = data.fetch("names")
      @rule_keys, @rule_lines, @rule_parents, @rule_positions =
        data.values_at("rule_keys", "rule_lines", "rule_parents", "rule_positions")
    end
  end
end
