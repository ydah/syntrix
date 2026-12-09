# frozen_string_literal: true

require "digest"
require "fileutils"
require "json"
require "lrama"
require "yaml"
require_relative "prepare_grammar"

module TableBuilder
  FIELDS = %i[
    yyfinal yylast yyntokens yypact_ninf yytable_ninf
    yypact yydefact yypgoto yydefgoto yytable yycheck yyr1 yyr2
  ].freeze

  def self.prepare(source, path)
    grammar = Lrama::Parser.new(source, path, false, false, {}).parse
    unless grammar.no_stdlib
      stdlib_path = Lrama::Command::STDLIB_FILE_PATH
      stdlib = Lrama::Parser.new(File.binread(stdlib_path), stdlib_path, false, false, {}).parse
      grammar.prepend_parameterized_rules(stdlib.parameterized_rules)
    end
    grammar.prepare
    grammar.validate!
    grammar
  end

  def self.rule_key(rule)
    lhs, *rhs = [rule.lhs, *rule.rhs].map { |symbol| symbol.id.s_value.sub(/\A(\$?@)\d+\z/, '\1') }
    "#{lhs}: #{rhs.join(" ")}"
  end

  def self.build(source, path, version)
    grammar = prepare(source, path)
    states = Lrama::States.new(grammar, Lrama::Tracer.new($stderr))
    states.compute
    unless states.sr_conflicts_count.zero? && states.rr_conflicts_count.zero?
      abort "#{path} has #{states.sr_conflicts_count} shift/reduce and #{states.rr_conflicts_count} reduce/reduce conflicts"
    end

    context = Lrama::Context.new(states)
    table = { "ruby" => version }
    FIELDS.each { |field| table[field.to_s] = context.public_send(field) }
    terms = states.terms.sort_by(&:number)
    abort "#{path} does not number its terminals from zero" unless terms.map(&:number) == (0...terms.size).to_a
    table["terms"] = terms.to_h { |term| [term.id.s_value, term.number] }
    table["names"] = terms.map(&:display_name)
    table["rules"] = grammar.rules.map do |rule|
      row = [rule_key(rule), rule.lineno]
      row.concat([rule_key(rule.original_rule), rule.position_in_original_rule_rhs]) if rule.original_rule
      row
    end

    [table, {
      "states" => context.yynstates, "rules" => context.yynrules, "terms" => context.yyntokens,
      "mid_rules" => grammar.rules.count(&:original_rule)
    }]
  end

  # Writes the plain-text format that Syntrix::Table.read loads.
  def self.dump(table)
    lines = ["format\t3"]
    lines << "ruby\t#{table["ruby"]}" if table["ruby"]
    FIELDS.each do |field|
      value = table.fetch(field.to_s)
      entries = value.is_a?(Array) ? value : [value]
      abort "#{field} has an entry that is not an integer" unless entries.all?(Integer)
      lines << "#{field}\t#{entries.join(" ")}"
    end
    names = table.fetch("names")
    abort "Terminal names do not match the terminals" unless table.fetch("terms").values == (0...names.size).to_a
    table.fetch("terms").each_key.zip(names) do |id, name|
      abort "Terminal #{id.inspect} cannot be written as one tab-separated line" if "#{id}#{name}".match?(/[\t\r\n]/) || id.empty?
      lines << "term\t#{id}\t#{name}"
    end
    table.fetch("rules").each { |rule| lines << "rule\t#{rule.join("\t")}" }
    lines.join("\n") << "\n"
  end

  def self.write_all(output, root: File.expand_path("..", __dir__))
    FileUtils.mkdir_p(output)
    sources = Dir.glob(File.join(root, "grammars/*/SOURCE.yml"))
    sources.sort_by! { |path| File.basename(File.dirname(path)).split(".").map(&:to_i) }
    manifest = sources.to_h do |metadata|
      path = File.join(File.dirname(metadata), "parse.y")
      version = File.basename(File.dirname(path))
      raw = File.binread(path)
      source, changes = GrammarPreparation.prepare(raw)
      upstream = YAML.safe_load_file(metadata)
      unless upstream["sha256"] == Digest::SHA256.hexdigest(raw) &&
             upstream["compile_sha256"] == Digest::SHA256.file(File.join(File.dirname(path), "compile.c")).hexdigest &&
             upstream["keywords_sha256"] == Digest::SHA256.file(File.join(File.dirname(path), "defs/keywords")).hexdigest &&
             upstream["prepared_sha256"] == Digest::SHA256.hexdigest(source) &&
             upstream["preprocessing"] == changes
        abort "#{metadata} does not match the original and prepared grammars"
      end
      table, counts = build(source, path, version)
      text = dump(table)
      File.binwrite(File.join(output, "ruby-#{version}.txt"), text)
      [version, upstream.slice("tag", "commit", "sha256", "compile_sha256", "keywords_sha256", "prepared_sha256").merge(counts,
        "table_sha256" => Digest::SHA256.hexdigest(text))]
    end

    File.write(File.join(output, "manifest.json"), JSON.pretty_generate(
      "format" => 1, "lrama" => Lrama::VERSION, "tables" => manifest
    ) << "\n")
  end
end

TableBuilder.write_all(ARGV.fetch(0, "data/tables")) if $PROGRAM_NAME == __FILE__
