# frozen_string_literal: true

module Syntrix
  module CompileChecks
    Violation = Data.define(:message, :location)
    Context = Data.define(:loop_exit, :retry, :yield, :alternative_pattern)
    KEYWORD_LIMIT = 65_535

    def self.check(root, profile)
      return unless root.is_a?(Actions::Node)

      major, minor = profile.version.split(".", 3).map(&:to_i)
      class_yield = major < 3
      child_yield = major == 2 && minor < 7
      keyword_limit = ([major, minor] <=> [3, 4]) >= 0
      pending = [[root, Context.new(false, false, false, false)]]

      until pending.empty?
        node, context = pending.pop
        if node.kind == :defined
          argument = node.children.first
          if !profile.on?(:defined_does_not_evaluate_receiver) && argument&.kind == :receiver_call &&
             argument.value.is_a?(Actions::Node)
            pending << [argument.value, context]
          end
          next
        end

        message = case node.kind
        when :break, :next, :redo
          "Invalid #{node.kind}" unless context.loop_exit
        when :retry
          "Invalid retry" unless context.retry
        when :yield
          "Invalid yield" unless context.yield
        when :pattern_binding, :pattern_keyword_rest
          "illegal variable in alternative pattern (#{node.value})" if context.alternative_pattern && !node.value.start_with?("_")
        when :keyword_parameters
          if keyword_limit && node.value > KEYWORD_LIMIT
            "too many keyword parameters (#{node.value}, maximum is #{KEYWORD_LIMIT})"
          end
        when :keyword_arguments
          if keyword_limit && node.value && node.value > KEYWORD_LIMIT
            count = unique_keyword_count(node.children.first)
            "too many keyword arguments (#{count}, maximum is #{KEYWORD_LIMIT})" if count > KEYWORD_LIMIT
          end
        end
        return Violation.new(message, node.location) if message

        child_context = case node.kind
        when :method
          Context.new(false, false, true, false)
        when :class, :module, :singleton_class
          context.with(retry: false, yield: class_yield, alternative_pattern: false)
        when :block
          context.with(loop_exit: true, retry: false, yield: context.yield || child_yield, alternative_pattern: false)
        when :loop
          context.with(loop_exit: true)
        when :rescue
          context.with(retry: true, yield: context.yield || child_yield)
        when :ensure
          context.with(retry: false)
        when :pattern_alternative
          context.with(alternative_pattern: true)
        else
          context
        end
        node.children.reverse_each { |child| pending << [child, child_context] }
      end
      nil
    end

    def self.unique_keyword_count(associations)
      keys = {}
      pending = [associations]
      until pending.empty?
        node = pending.pop
        if node.kind == :association
          keys[node.value] = true
        else
          pending.concat(node.children)
        end
      end
      keys.size
    end
    private_class_method :unique_keyword_count
  end
end
