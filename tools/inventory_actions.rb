# frozen_string_literal: true

require_relative "build_tables"

module ActionInventory
  TAGS = {
    "lex_state" => /SET_LEX_STATE/,
    "cond_cmdarg" => /\b(?:COND|CMDARG)_(?:PUSH|POP|SET|P)\b/,
    "scope" => /\b(?:local_push|local_pop|dyna_push|dyna_pop|local_var|arg_var|shadowing_lvar|new_bv|assignable|numparam_\w+|it_id|vtable_add)\b/,
    "ctxt" => /p->(?:ctxt|in_def|in_class|in_kwarg|in_argdef)/,
    "lexer_field" => /p->(?:command_start|lex\.(?:paren_nest|lpar_beg|brace_nest))/,
    "error" => /\b(?:yyerror0|yyerror1|yyerror|compile_error|parser_yyerror|backref_error|error_duplicate_pattern_\w+|reg_fragment_check|value_expr|reg_named_capture_assign|match_op)\b/
  }.freeze

  def self.rows(source, path)
    prepared, = GrammarPreparation.prepare(source)
    TableBuilder.prepare(prepared, path).rules.filter_map do |rule|
      action = rule.token_code&.s_value
      next unless action

      tags = TAGS.keys.select { |tag| TAGS.fetch(tag).match?(action) }
      first_line = action.lstrip.lines.first.to_s.strip
      [TableBuilder.rule_key(rule), rule.lineno, tags.join(","), first_line.empty? ? "{}" : first_line]
    end
  end
end

if $PROGRAM_NAME == __FILE__
  version = ARGV.first
  abort "Usage: ruby tools/inventory_actions.rb VERSION" unless ARGV.size == 1 && /\A\d+\.\d+\.\d+(?:-preview\d+)?\z/.match?(version)

  root = File.expand_path("..", __dir__)
  source = File.join(root, "grammars", version, "parse.y")
  directory = File.join(root, "docs/inventory")
  FileUtils.mkdir_p(directory)
  rows = ActionInventory.rows(File.binread(source), source)
  File.write(File.join(directory, "actions-#{version}.tsv"), rows.map { |row|
    row.map { |value| value.to_s.gsub("\t", "\\t") }.join("\t")
  }.join("\n") << "\n")
end
