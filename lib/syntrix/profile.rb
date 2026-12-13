# frozen_string_literal: true

require_relative "unicode_properties"

module Syntrix
  class VersionProfile
    SINCE = Ractor.make_shareable({
      parser_uses_nested_command_stack: [2, 6],
      grammar_has_backslash_token: [2, 6],
      lexer_skips_comment_before_leading_dot: [2, 7],
      lexer_has_beginless_ranges: [2, 7],
      lexer_recognizes_numbered_parameters: [2, 7],
      lexer_rejects_numbered_names: [3, 0],
      lexer_rejects_circular_argument_references: [2, 7],
      compile_allows_conditional_exit_values: [2, 6],
      value_expr_reads_missing_branch_as_value: [2, 7],
      one_line_in_pattern_has_value: [3, 0],
      lexer_normalizes_regexp_control_escapes: [3, 1],
      argdef_dots_are_tbdot3: [3, 1],
      lexer_quoted_labels_use_labeled_state: [3, 2],
      lexer_class_uses_primary_keywords: [3, 2],
      lexer_preserves_newline_span: [3, 2],
      lexer_leaves_fraction_to_dot: [2, 7],
      lexer_numeric_ends_in_end_only: [2, 6],
      lexer_uses_single_quotes_in_errors: [3, 4],
      lexer_rewinds_incomplete_exponent: [3, 3],
      forwarding_reports_block_conflicts: [3, 3],
      forward_all_excludes_block_forwarding: [3, 4],
      forward_all_registers_keyword_rest: [3, 4],
      defined_does_not_evaluate_receiver: [4, 0],
      pattern_checks_captures_in_alternative_operand: [4, 1],
      compile_rejects_yield_in_toplevel_blocks: [2, 7],
      compile_rejects_yield_in_class_body: [3, 0],
      compile_explains_invalid_retry: [3, 3],
      compile_limits_keyword_count: [3, 4],
      super_ignores_block_argument_conflict: [3, 3],
      parser_has_implicit_it: [3, 4],
      parser_rejects_index_assignment_arguments: [3, 4],
      parser_rewords_numbered_parameter_errors: [4, 0],
      parser_rejects_forwarding_in_lambda_parameters: [3, 4],
      parser_rejects_return_in_singleton_class: [3, 4],
      singleton_rejects_interpolated_symbols: [3, 3],
      parser_rejects_safe_navigation_in_multiple_assignment: [2, 7],
      value_expr_checks_rescue_and_ensure: [3, 4],
      lexer_reads_backslash_at_eof_as_newline_character: [3, 2],
      pattern_checks_rest_variable_duplicates: [3, 3],
      lexer_loses_dot_after_integer_at_eof: [2, 5],
      lexer_treats_numbered_names_as_variables: [3, 2],
      method_leaks_numbered_parameter_to_block: [3, 2],
      parser_reserves_numbered_names_in_blocks: [4, 1],
      lexer_rejects_invalid_global_names: [3, 3],
      lexer_continues_before_leading_logical: [4, 0],
      interpolation_preserves_lambda_parenthesis: [3, 4],
      command_block_attaches_to_jump_argument: [3, 4],
      singleton_checks_last_expression: [3, 3],
      singleton_clears_argument_definition: [3, 4],
      compile_skips_static_branches: [3, 3],
      compile_unwraps_parenthesized_condition: [3, 4],
      regexp_drops_comment_in_group_name: [3, 2],
      regexp_empties_comment_in_group_name: [3, 3],
      method_leaks_return_permission: [3, 4]
    })
    BEFORE = Ractor.make_shareable({
      lexer_rejects_circular_argument_references: [3, 4],
      super_ignores_block_argument_conflict: [3, 4],
      lexer_reads_backslash_at_eof_as_newline_character: [3, 4],
      lexer_loses_dot_after_integer_at_eof: [3, 3],
      method_leaks_numbered_parameter_to_block: [3, 3],
      regexp_drops_comment_in_group_name: [3, 3],
      method_leaks_return_permission: [4, 1]
    })

    attr_reader :version

    def initialize(version)
      @version = version
      @series = version.split(".").first(2).map(&:to_i).freeze
    end

    def numbered_parameter?(name)
      name.bytesize == 2 && name.getbyte(0) == 95 && name.getbyte(1).between?(49, 57) &&
        on?(:lexer_recognizes_numbered_parameters)
    end

    # Onigmo reads a property name without case, spaces, hyphens or
    # underscores.
    def unicode_property?(name)
      since = UNICODE_PROPERTIES[name.downcase.delete(" _-")]
      !since || !(@series <=> since).negative?
    end

    def on?(flag)
      return false if (@series <=> SINCE.fetch(flag)).negative?

      limit = BEFORE[flag]
      !limit || (@series <=> limit).negative?
    end
  end
end
