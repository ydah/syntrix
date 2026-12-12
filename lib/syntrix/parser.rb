# frozen_string_literal: true

module Syntrix
  class Parser
    Outcome = Data.define(:verdict, :token, :expected, :value)
    # A Struct, not Data: one is built per reduction and Data#initialize takes keywords.
    Reduction = Struct.new(:signature, :line, :parent, :position, :values, :locations, :location, :lookahead)

    def initialize(table, trace: nil, reduce: nil)
      @table = table
      @trace = trace
      @reduce = reduce
    end

    def parse(input, tokens: nil)
      table = @table
      pact = table.pact
      actions = table.actions
      checks = table.checks
      defaults = table.default_actions
      last_entry = table.last
      trace = @trace
      states = [0]
      depth = 0
      values = [nil]
      locations = [(input.initial_location if input.respond_to?(:initial_location))]
      lookahead = nil
      symbol = nil

      loop do
        state = states[depth]
        base = pact[state]
        action = defaults[state]

        if base
          unless lookahead
            lookahead = read_token(input)
            tokens&.push(lookahead)
            symbol = table.terms[lookahead.symbol]
            return Outcome.new(:inconclusive, lookahead, [], nil) unless symbol
          end
          index = base + symbol
          if index >= 0 && index <= last_entry && checks[index] == symbol
            action = actions[index]
          end
        end

        if !action || action.zero?
          trace_token("error", lookahead, symbol) if trace
          return Outcome.new(:invalid, lookahead, expected(state), nil)
        end

        if action.positive?
          trace_token("shift", lookahead, symbol) if trace
          return Outcome.new(:valid, nil, [], values.last) if action == table.final

          depth += 1
          states[depth] = action
          values << lookahead.value
          locations << lookahead.location
          lookahead = nil
          next
        end

        rule = -action
        count = table.rule_size.fetch(rule)
        depth -= count
        rhs_values = values.pop(count)
        rhs_locations = locations.pop(count)
        index = rule - 1
        signature = table.rule_keys.fetch(index)
        location = reduction_location(signature, rhs_locations, locations.last)
        value = if @reduce
          position = table.rule_positions[index]
          context = Reduction.new(signature, table.rule_lines.fetch(index),
            table.rule_parents[index], position, position ? values.last(position) : rhs_values,
            position ? locations.last(position) : rhs_locations, location, lookahead)
          @reduce.call(context)
        else
          rhs_values.first
        end
        if trace
          lhs_name = signature.split(":", 2).first
          trace << ["reduce", lhs_name, trace_range(location), "parse.y:#{table.rule_lines.fetch(index)}"].join("\t")
        end

        lhs = table.rule_lhs.fetch(rule)
        top = states[depth]
        goto_base = table.pgoto[lhs]
        index = goto_base && goto_base + top
        next_state = if index && index >= 0 && index <= last_entry && checks[index] == top
          actions[index]
        else
          table.defgoto[lhs]
        end
        depth += 1
        states[depth] = next_state
        locations << location
        values << value
      end
    end

    private

    def read_token(input)
      input.respond_to?(:next_token) ? input.next_token : input.next
    end

    def reduction_location(signature, rhs, previous)
      if (first = rhs.first)
        last = rhs.last
        if signature == "term: '\\n'"
          first.source.location(first.start_offset, first.start_offset)
        elsif first.equal?(last) || (first.end_offset == last.end_offset && first.end_on_previous_line == last.end_on_previous_line)
          first
        else
          first.source.location(first.start_offset, last.end_offset, end_on_previous_line: last.end_on_previous_line)
        end
      elsif previous
        previous.length.zero? ? previous : previous.source.location(previous.end_offset, previous.end_offset)
      end
    end

    def trace_range(location)
      location ? location.trace_range : "1.0-1.0"
    end

    def trace_token(event, token, symbol)
      if token
        @trace << [event, @table.names.fetch(symbol), trace_range(token.location)].join("\t")
      else
        @trace << [event, '"end-of-input"'].join("\t")
      end
    end

    def expected(state)
      base = @table.pact[state]
      return [] unless base

      @table.symbols.each_index.filter_map do |symbol|
        next if symbol == 1 || symbol == 2

        index = base + symbol
        if index >= 0 && index <= @table.last && @table.checks[index] == symbol &&
           (action = @table.actions[index]) && !action.zero?
          @table.symbols[symbol]
        end
      end
    end
  end
end
