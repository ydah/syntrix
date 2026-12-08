# frozen_string_literal: true

module Syntrix::Rules
  define :forwarding_arguments, "2.7", "argument forwarding (...)",
    forwarding_parameter_node: nil, forwarding_arguments_node: nil

  define :leading_forwarding_arguments, "2.7", "argument forwarding with leading parameters",
    parameters_node: ->(node, _) { node.keyword_rest.location if node.keyword_rest&.type == :forwarding_parameter_node && !node.requireds.empty? }

  define :no_keywords_parameter, "2.7", "the **nil parameter",
    no_keywords_parameter_node: nil

  define :anonymous_block_parameter, "3.1", "anonymous block parameter (&)",
    block_parameter_node: ->(node, _) { node.operator_loc if node.name.nil? },
    block_argument_node: ->(node, _) { node.operator_loc if node.expression.nil? }

  define :anonymous_rest_forwarding, "3.2", "anonymous rest argument forwarding (*)",
    arguments_node: ->(node, _) {
      node.arguments.find { |argument| argument.type == :splat_node && argument.expression.nil? }&.operator_loc
    }

  define :anonymous_keyword_forwarding, "3.2", "anonymous keyword argument forwarding (**)",
    keyword_hash_node: ->(node, _) {
      node.elements.find { |element| element.type == :assoc_splat_node && element.value.nil? }&.operator_loc
    }

  def self.numbered_read(node, block)
    node.location if block && /\A_[1-9]\z/.match?(node.name)
  end
  define :numbered_parameters, "2.7", "numbered block parameters",
    severity: :warning, local_variable_read_node: ->(node, block) { numbered_read(node, block) },
    call_node: ->(node, block) { numbered_read(node, block) if node.variable_call? }

  define :implicit_it, "3.4", "the implicit it block parameter",
    severity: :warning, call_node: ->(node, block) {
      node.location if block && block.parameters.nil? && node.variable_call? && node.name == :it
    }
end
