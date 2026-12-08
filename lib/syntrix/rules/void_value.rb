# frozen_string_literal: true

module Syntrix::Rules
  def self.conditional_exit(node)
    branches = nil
    loop do
      case node&.type
      when :if_node
        (branches ||= []) << node.subsequent
        node = node.statements
      when :unless_node
        (branches ||= []) << node.else_clause
        node = node.statements
      when :statements_node
        node = node.body.last
      when :parentheses_node
        node = node.body
      when :else_node
        node = node.statements
      when :return_node, :break_node, :next_node, :redo_node, :retry_node
        return node.location if branches
        return
      else
        return if branches.nil? || branches.empty?

        node = branches.pop
      end
    end
  end

  write_value = ->(node, _) { conditional_exit(node.value) }
  left_value = ->(node, _) { conditional_exit(node.left) }

  define :conditional_exit_value, "2.6", "a control-flow exit in a conditional value",
    call_node: ->(node, _) { conditional_exit(node.receiver) },
    arguments_node: ->(node, _) {
      node.arguments.lazy.filter_map { |argument| conditional_exit(argument) }.first
    },
    array_node: ->(node, _) {
      node.elements.lazy.filter_map do |element|
        conditional_exit(element.type == :splat_node ? element.expression : element)
      end.first
    },
    assoc_node: ->(node, _) { conditional_exit(node.key) || conditional_exit(node.value) },
    assoc_splat_node: write_value,
    local_variable_write_node: write_value,
    instance_variable_write_node: write_value,
    class_variable_write_node: write_value,
    global_variable_write_node: write_value,
    constant_write_node: write_value,
    constant_path_write_node: write_value,
    multi_write_node: write_value,
    and_node: left_value,
    or_node: left_value
end
