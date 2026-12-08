# frozen_string_literal: true

module Syntrix
  module PrismErrors
    BEFORE = {
      parameter_numbered_reserved: "3.0",
      numbered_parameter_ordinary: "2.7",
      numbered_parameter_inner_block: "2.7",
      numbered_parameter_outer_block: "2.7",
      parameter_circular: "2.7"
    }.freeze
    CLASS_SCOPES = %i[class_node module_node singleton_class_node].freeze
    # CRuby accepted block redeclarations of anonymous method parameters through Ruby 3.2.
    FORWARDING_CONFLICT_SINCE = {
      argument_conflict_ampersand: "3.1",
      argument_conflict_star: "3.2",
      argument_conflict_star_star: "3.2"
    }.freeze
    SCOPED_ERRORS = {
      invalid_yield: :yield_node,
      argument_no_forwarding_ampersand: :block_argument_node
    }.freeze

    def self.filter(errors, series, ast)
      return errors if errors.empty?

      errors = errors.reject do |error|
        cutoff = BEFORE[error.type]
        since = FORWARDING_CONFLICT_SINCE[error.type]
        cutoff && series < cutoff || since && series >= since && series < "3.3"
      end
      pending = errors.group_by do |error|
        node_type = SCOPED_ERRORS[error.type]
        next unless node_type && (node_type == :yield_node || series.between?("3.1", "3.3"))

        [node_type, error.location.start_offset]
      end
      pending.delete(nil)
      return errors if pending.empty?

      ignored = []
      stack = [[ast, nil]]
      until stack.empty? || pending.empty?
        path = stack.pop
        node, ancestors = path
        if node.type == :yield_node || node.type == :block_argument_node
          matches = pending.delete([node.type, node.location.start_offset])
          ignored.concat(matches) if matches && acceptable?(node, ancestors, series)
        end
        node.compact_child_nodes.reverse_each { |child| stack << [child, path] }
      end
      errors - ignored
    end

    def self.acceptable?(node, ancestors, series)
      rescue_header = false
      child = node
      while ancestors
        parent, ancestors = ancestors
        case parent.type
        when :def_node
          unless child.equal?(parent.receiver)
            return rescue_header if node.type == :yield_node

            return child.equal?(parent.body) &&
              parent.parameters&.keyword_rest&.type == :forwarding_parameter_node
          end
        when *CLASS_SCOPES
          return node.type == :yield_node && series < "3.0" if child.equal?(parent.body)
        when :rescue_node
          rescue_header ||= parent.reference.equal?(child) ||
            parent.exceptions.any? { |exception| exception.equal?(child) }
        when :block_node, :lambda_node
          if node.type == :block_argument_node && series == "3.3" && child.equal?(parent.body)
            parameters = parent.parameters
            block = parameters&.type == :block_parameters_node ? parameters.parameters&.block : nil
            return false if block && block.name.nil?
          end
        end
        child = parent
      end
      false
    end

    private_class_method :acceptable?
  end
end
