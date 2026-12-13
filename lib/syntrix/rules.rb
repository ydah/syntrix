# frozen_string_literal: true

module Syntrix
  module Rules
    Rule = Data.define(:feature, :since, :summary, :severity)
    Hit = Data.define(:rule, :location)
    DEFINITIONS = Ractor.make_shareable([
      [:endless_range, "2.6", "an endless range", :error],
      [:beginless_range, "2.7", "a beginless range", :error],
      [:pattern_matching, "2.7", "pattern matching", :error],
      [:hash_pattern, "2.7", "a hash pattern", :error],
      [:find_pattern, "3.0", "a find pattern", :error],
      [:match_predicate, "3.0", "a Boolean result from one-line pattern matching", :warning],
      [:rightward_assignment, "3.0", "rightward assignment", :error],
      [:implicit_hash_value, "3.1", "an omitted hash or keyword value", :error],
      [:pin_expression, "3.1", "a pinned expression", :error],
      [:endless_method, "3.0", "an endless method definition", :error],
      [:endless_command, "3.1", "a command call in an endless method definition", :error],
      [:multi_assignment_rescue, "2.7", "rescue binding inside multiple assignment", :warning],
      [:comment_in_method_chain, "2.7", "a comment between chained calls", :error],
      [:forwarding_arguments, "2.7", "argument forwarding (...)", :error],
      [:leading_forwarding_arguments, "2.7", "argument forwarding with leading parameters", :error],
      [:no_keywords_parameter, "2.7", "the **nil parameter", :error],
      [:anonymous_block_parameter, "3.1", "anonymous block parameter (&)", :error],
      [:anonymous_rest_forwarding, "3.2", "anonymous rest argument forwarding (*)", :error],
      [:anonymous_keyword_forwarding, "3.2", "anonymous keyword argument forwarding (**)", :error],
      [:numbered_parameters, "2.7", "numbered block parameters", :warning],
      [:implicit_it, "3.4", "the implicit it block parameter", :warning],
      [:conditional_exit_value, "2.6", "a control-flow exit in a conditional value", :error],
      [:missing_branch_exit_value, "2.7", "a control-flow exit in a conditional value without else", :error],
      [:leading_logical_operator, "4.0", "a logical operator at the start of a line", :error]
    ].map { |definition| Rule.new(*definition) })

    BLANK = /\A(?:[ \t\f\v\r\n]|\\\r?\n|#[^\n]*)*\z/n

    def self.explanation(hits, rejected)
      return unless rejected

      hits.select do |hit|
        location = hit.location
        hit.rule.severity == :error && location.start_offset <= rejected.start_offset &&
          (rejected.start_offset <= location.end_offset ||
            location.end_offset == rejected.start_offset - 1 && location.end_line == rejected.start_line ||
            location.source.bytes.byteslice(location.end_offset...rejected.start_offset).match?(BLANK))
      end.min_by { |hit| [(rejected.start_offset - hit.location.end_offset).clamp(0, Float::INFINITY), hit.location.length] }
    end
  end
end
