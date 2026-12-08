# frozen_string_literal: true

module Syntrix
  class Recognizer
    Outcome = Data.define(:verdict, :token, :expected)

    def initialize(table, stack_limit: 64)
      @final, @last = table.final, table.last
      @pact, @defaults = table.pact, table.default_actions
      @pgoto, @defgoto = table.pgoto, table.defgoto
      @actions, @checks = table.actions, table.checks
      @lhs, @sizes, @symbols = table.rule_lhs, table.rule_size, table.symbols
      @stack_limit = stack_limit
    end

    def check(tokens)
      stacks = [[0]]
      tokens.each do |token|
        candidates = token.candidates
        failures = []
        if stacks.length == 1 && candidates.length == 1
          stack = stacks.first
          state = advance(stack, candidates.first)
          return Outcome.new(:valid, nil, []) if state == @final
          next if state

          failures << stack.last
        else
          next_stacks = {}
          stacks.each do |stack|
            candidates.each do |symbol|
              branch = candidates.length == 1 ? stack : stack.dup
              state = advance(branch, symbol)
              return Outcome.new(:valid, nil, []) if state == @final

              if state
                next_stacks[branch] = true
              else
                failures << branch.last
              end
            end
          end
          if next_stacks.size > @stack_limit
            return Outcome.new(:inconclusive, token, [])
          end
          stacks = next_stacks.keys
          next unless stacks.empty?
        end

        return Outcome.new(:invalid, token, expected(failures.uniq))
      end

      Outcome.new(:invalid, nil, expected(stacks.map(&:last).uniq))
    end

    private

    def advance(stack, symbol)
      loop do
        state = stack.last
        base = @pact[state]
        index = base && base + symbol
        action = if index && index >= 0 && index <= @last && @checks[index] == symbol
          @actions[index]
        else
          @defaults[state]
        end

        return if !action || action.zero?
        if action.positive?
          stack << action
          return action
        end

        rule = -action
        size = @sizes[rule]
        stack.pop(size) unless size.zero?
        lhs = @lhs[rule]
        top = stack.last
        base = @pgoto[lhs]
        index = base && base + top
        if index && index >= 0 && index <= @last && @checks[index] == top
          stack << @actions[index]
        else
          stack << @defgoto[lhs]
        end
      end
    end

    def expected(states)
      @symbols.each_index.filter_map do |symbol|
        next if symbol == 1 || symbol == 2

        @symbols[symbol] if states.any? do |state|
          base = @pact[state]
          index = base && base + symbol
          index && index >= 0 && index <= @last && @checks[index] == symbol &&
            @actions[index] && !@actions[index].zero?
        end
      end
    end
  end
end
