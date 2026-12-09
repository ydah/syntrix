# frozen_string_literal: true

require_relative "node"

module Syntrix
  module CompileChecks
    Violation = Data.define(:message, :location)
    Context = Data.define(:loop_exit, :retry, :yield, :alternative_pattern)
    KEYWORD_LIMIT = 65_535
    RETRY_DIAGNOSTICS = {
      before_rescue: "Invalid retry without rescue",
      after_else: "Invalid retry after else",
      after_ensure: "Invalid retry after ensure"
    }.freeze

    def self.check(root, profile)
      return unless root.is_a?(Node)

      major, minor = profile.version.split(".", 3).map(&:to_i)
      class_yield = major < 3
      child_yield = major == 2 && minor < 7
      retry_context_diagnostics = ([major, minor] <=> [3, 3]) >= 0
      keyword_limit = ([major, minor] <=> [3, 4]) >= 0
      pending = [[root, Context.new(false, :before_rescue, false, false)]]

      until pending.empty?
        node, context = pending.pop
        if node.kind == :defined
          argument = node.children.first
          if !profile.on?(:defined_does_not_evaluate_receiver) && argument&.kind == :receiver_call &&
             argument.value.is_a?(Node)
            pending << [argument.value, context]
          end
          next
        end

        message = case node.kind
        when :break, :next, :redo
          "Invalid #{node.kind}" unless context.loop_exit
        when :retry
          unless context.retry == :rescue
            retry_context_diagnostics ? RETRY_DIAGNOSTICS.fetch(context.retry, "Invalid retry") : "Invalid retry"
          end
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
          Context.new(false, :before_rescue, true, false)
        when :class, :module, :singleton_class
          context.with(retry: :before_rescue, yield: class_yield, alternative_pattern: false)
        when :block
          retry_scope = context.retry == :rescue ? :compiled_scope : context.retry
          context.with(loop_exit: true, retry: retry_scope, yield: context.yield || child_yield, alternative_pattern: false)
        when :loop
          context.with(loop_exit: true)
        when :rescue
          context.with(retry: :rescue, yield: context.yield || child_yield)
        when :ensure
          retry_scope = %i[rescue compiled_scope].include?(context.retry) ? :compiled_scope : :after_ensure
          context.with(retry: retry_scope)
        when :rescue_else
          %i[rescue compiled_scope].include?(context.retry) ? context : context.with(retry: :after_else)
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
