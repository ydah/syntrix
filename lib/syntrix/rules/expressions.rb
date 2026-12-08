# frozen_string_literal: true

module Syntrix::Rules
  define :endless_range, "2.6", "an endless range",
    range_node: ->(node, _) { node.operator_loc if node.right.nil? }

  define :beginless_range, "2.7", "a beginless range",
    range_node: ->(node, _) { node.operator_loc if node.left.nil? }

  define :pattern_matching, "2.7", "pattern matching",
    case_match_node: ->(node, _) { node.case_keyword_loc },
    match_predicate_node: ->(node, _) { node.operator_loc }

  define :hash_pattern, "2.7", "a hash pattern", hash_pattern_node: nil
  define :find_pattern, "3.0", "a find pattern", find_pattern_node: nil

  define :match_predicate, "3.0", "a Boolean result from one-line pattern matching",
    severity: :warning, match_predicate_node: ->(node, _) { node.operator_loc }

  define :rightward_assignment, "3.0", "rightward assignment",
    match_required_node: ->(node, _) { node.operator_loc }

  define :implicit_hash_value, "3.1", "an omitted hash or keyword value",
    implicit_node: nil

  define :pin_expression, "3.1", "a pinned expression",
    pinned_expression_node: ->(node, _) { node.operator_loc }

  define :endless_method, "3.0", "an endless method definition",
    def_node: ->(node, _) { node.equal_loc }

  define :endless_command, "3.1", "a command call in an endless method definition",
    def_node: ->(node, _) {
      body = node.body
      body = body.body.first if body&.type == :statements_node
      if node.equal_loc && body&.type == :call_node && body.arguments && !body.opening_loc &&
         !body.attribute_write? && (body.receiver.nil? || body.call_operator_loc) &&
         body.message_loc && body.message_loc.end_offset <= body.arguments.location.start_offset
        body.message_loc
      end
    }

  define :multi_assignment_rescue, "2.7", "rescue binding inside multiple assignment",
    severity: :warning, multi_write_node: ->(node, _) {
      node.value.keyword_loc if node.value.type == :rescue_modifier_node
    }

  define :comment_in_method_chain, "2.7", "a comment between chained calls",
    call_node: ->(node, _) {
      receiver = node.receiver
      operator = node.call_operator_loc
      if receiver && operator && receiver.location.end_line < operator.start_line
        gap = receiver.location.join(operator).slice.byteslice(
          receiver.location.length, operator.start_offset - receiver.location.end_offset
        )
        operator if gap.b.match?(/\n[ \t]*#/)
      end
    }
end
