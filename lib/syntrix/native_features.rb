# frozen_string_literal: true

require_relative "rules"
require_relative "targets"

module Syntrix
  class NativeFeatures
    REDUCTIONS = Ractor.make_shareable({
      "range_expr_arg: arg tDOT2" => [[:endless_range, 1]],
      "range_expr_arg: arg tDOT3" => [[:endless_range, 1]],
      "range_expr_arg: tBDOT2 arg" => [[:beginless_range, 0]],
      "range_expr_arg: tBDOT3 arg" => [[:beginless_range, 0]],
      "range_expr_p_primitive: p_primitive tDOT2" => [[:endless_range, 1]],
      "range_expr_p_primitive: p_primitive tDOT3" => [[:endless_range, 1]],
      "range_expr_p_primitive: tBDOT2 p_primitive" => [[:beginless_range, 0]],
      "range_expr_p_primitive: tBDOT3 p_primitive" => [[:beginless_range, 0]],
      "p_case_body: keyword_in p_in_kwarg p_pvtbl p_pktbl p_top_expr then $@ compstmt_stmts p_cases" => [[:pattern_matching, 0]],
      "expr: arg keyword_in $@ p_in_kwarg p_pvtbl p_pktbl p_top_expr_body" => [[:pattern_matching, 1]],
      "expr: arg tASSOC $@ p_in_kwarg p_pvtbl p_pktbl p_top_expr_body" => [[:rightward_assignment, 1]],
      "p_kwargs: p_kwarg ',' p_any_kwrest" => [[:hash_pattern, nil]],
      "p_kwargs: p_kwarg" => [[:hash_pattern, nil]],
      "p_kwargs: p_kwarg ','" => [[:hash_pattern, nil]],
      "p_kwargs: p_any_kwrest" => [[:hash_pattern, nil]],
      "p_expr_basic: tLBRACE rbrace" => [[:hash_pattern, nil]],
      "p_find: p_rest ',' p_args_post ',' p_rest" => [[:find_pattern, nil]],
      "assoc: tLABEL" => [[:implicit_hash_value, 0]],
      "p_expr_ref: '^' tLPAREN expr_value rparen" => [[:pin_expression, 0]],
      "def_endless_method_endless_arg: defn_head f_opt_paren_args '=' endless_arg" => [[:endless_method, 2]],
      "def_endless_method_endless_arg: defs_head f_opt_paren_args '=' endless_arg" => [[:endless_method, 2]],
      "def_endless_method_endless_command: defn_head f_opt_paren_args '=' endless_command" => [[:endless_method, 2], [:endless_command, 3]],
      "def_endless_method_endless_command: defs_head f_opt_paren_args '=' endless_command" => [[:endless_method, 2], [:endless_command, 3]],
      "args_forward: tBDOT3" => [[:forwarding_arguments, 0]],
      "paren_args: '(' args ',' args_forward rparen" => [[:leading_forwarding_arguments, 3]],
      "f_no_kwarg: p_kwnorest" => [[:no_keywords_parameter, 0]],
      "f_block_arg: blkarg_mark" => [[:anonymous_block_parameter, 0]],
      "block_arg: tAMPER" => [[:anonymous_block_parameter, 0]],
      "arg_splat: tSTAR" => [[:anonymous_rest_forwarding, 0]],
      "assoc: tDSTAR" => [[:anonymous_keyword_forwarding, 0]]
    })
    LOGICAL_OPERATORS = Ractor.make_shareable([
      "arg: arg tANDOP arg", "arg: arg tOROP arg", "expr: expr keyword_and expr", "expr: expr keyword_or expr"
    ])

    Block = Struct.new(:implicit, :reads)
    attr_writer :scope

    def initialize(series, warnings_only: false, scope: nil)
      @active = Rules::DEFINITIONS.each_with_object({}) do |rule, active|
        if Targets.before?(series, rule.since) && (!warnings_only || rule.severity == :warning)
          active[rule.feature] = rule
        end
      end
      @scope = scope
      @hits = []
      @contexts = [] if @active.key?(:numbered_parameters) || @active.key?(:implicit_it)
      @multiple_assignments = {} if @active.key?(:multi_assignment_rescue)
      @exit_values = {} if @active.key?(:conditional_exit_value) || @active.key?(:missing_branch_exit_value)
    end

    def call(rule)
      return if @active.empty?

      track_block(rule) if @contexts
      return if rule.parent

      REDUCTIONS[rule.signature]&.each do |feature, index|
        report(feature, index ? rule.locations[index] : rule.location)
      end
      track_forwarding(rule) if @active.key?(:leading_forwarding_arguments)
      track_multi_assignment(rule) if @multiple_assignments
      track_exit_value(rule) if @exit_values
      report(:match_predicate, rule.locations[1]) if rule.signature.start_with?("expr: arg keyword_in ")
      if @active.key?(:comment_in_method_chain) && ["call_op: '.'", "call_op: tANDDOT"].include?(rule.signature)
        report(:comment_in_method_chain, rule.location) if follows_comment?(rule.location)
      end
      if @active.key?(:leading_logical_operator) && LOGICAL_OPERATORS.include?(rule.signature)
        operator = rule.locations[1]
        report(:leading_logical_operator, operator) if line_start?(operator)
      end
    end

    def active? = !@active.empty?
    def hits = @hits.uniq.sort_by { |hit| hit.location.start_offset }

    private

    def report(feature, location)
      rule = @active[feature]
      @hits << Rules::Hit.new(rule, location) if rule && location
    end

    def track_forwarding(rule)
      if rule.signature == "args_forward: tBDOT3"
        @last_forward = rule.location
      elsif @last_forward && rule.signature.start_with?("f_args: ") && rule.signature.include?(" opt_args_tail")
        tail = rule.locations.last
        if tail.start_offset <= @last_forward.start_offset && tail.end_offset == @last_forward.end_offset
          report(:leading_forwarding_arguments, @last_forward)
        end
      end
    end

    def track_multi_assignment(rule)
      if rule.signature.match?(/\Astmt: mlhs '=' (?:lex_ctxt )?(?:mrhs_arg|command_call)\z/)
        @multiple_assignments[rule.location] = true
      elsif rule.signature.start_with?("stmt: stmt modifier_rescue ") && @multiple_assignments.delete(rule.locations.first)
        report(:multi_assignment_rescue, rule.locations[1])
      end
    end

    def line_start?(location)
      offset = location.start_offset
      newline = location.source.bytes.rindex("\n", offset - 1) if offset.positive?
      newline && location.source.bytes.byteslice(newline + 1...offset).match?(/\A[ \t]*\z/n)
    end

    def follows_comment?(location)
      bytes = location.source.bytes
      offset = location.start_offset
      return false if offset.zero?

      newline = bytes.rindex("\n", offset - 1)
      return false unless newline && bytes.byteslice(newline + 1...offset).match?(/\A[ \t]*\z/n)

      previous = newline.positive? ? bytes.rindex("\n", newline - 1) : nil
      bytes.byteslice((previous ? previous + 1 : 0)...newline).match?(/\A[ \t]*#/n)
    end

    def track_block(rule)
      if rule.parent
        case rule.parent
        when /\A(?:brace_body|do_body):/
          @contexts << Block.new(true, []) if rule.position.zero?
        when /\Alambda:/
          first = rule.parent.start_with?("lambda: tLAMBDA ") ? 1 : 0
          @contexts << Block.new(true, []) if rule.position == first
        when /\Aprimary: k_(?:class|module) /
          @contexts << nil
        when /\Aprimary: k_def /
          @contexts << nil if rule.position == rule.parent.split.index("fname")
        end
        return
      end

      case rule.signature
      when "def_name: fname"
        @contexts << nil
      when /\A(?:primary: (?:k_(?:class|module|def)|def[ns]_head)\b|def_endless_method_)/
        @contexts.pop
      when /\A(?:brace_body|do_body|lambda):/
        block = @contexts.pop
        block.reads.each { |feature, location| report(feature, location) } if block&.implicit
      when /\A(?:opt_block_param(?:_def)?|f_larglist):/
        if @contexts.last && rule.location && rule.location.length.positive?
          @contexts.last.implicit = false
        end
      when "var_ref: user_variable"
        track_block_read(rule.location)
      when "assoc: tLABEL"
        label = rule.location
        track_block_read(label.with(end_offset: label.end_offset - 1)) if label
      end
    end

    def track_block_read(location)
      block = @contexts.last
      return unless block&.implicit && location

      name = location.slice
      if @active.key?(:numbered_parameters) && name.match?(/\A_[1-9]\z/n)
        block.reads << [:numbered_parameters, location]
      elsif @active.key?(:implicit_it) && name == "it" && !@scope&.defined?(name)
        block.reads << [:implicit_it, location]
      end
    end

    # An exit value records whether it is void on Ruby 2.5, on 2.6 and from
    # 2.7, whose value_expr read the branches of an if differently.
    def track_exit_value(rule)
      case rule.signature
      when /\A(?:primary|command|stmt): (?:k_(?:return|break|next)(?:_arg)?|keyword_(?:redo|retry))\b/
        @exit_values[rule.location] = [rule.location, [true, true, true]]
      when /\A(?:primary: tLPAREN(?:_ARG)? |opt_else: k_else )/
        relay_exit(rule, rule.locations[1])
      when /\A(?:compstmt_stmts|bodystmt):/
        relay_exit(rule, rule.locations.first)
      when /\Astmts:/
        relay_exit(rule, rule.locations.last)
      when /\A(?:primary: k_(?:if|unless) |if_tail: k_elsif )/
        tail = rule.locations[4]
        relay_conditional(rule, rule.locations[3], tail.start_offset == tail.end_offset ? nil : tail)
      when /\Astmt: stmt modifier_(?:if|unless) /
        relay_conditional(rule, rule.locations.first, nil)
      when /\A(?:value_expr_|arg: arg t(?:AND|OR)OP )/
        report_conditional_exit(rule.locations.first)
      when /\A(?:op_)?asgn_(?:arg|command)_rhs:/
        report_conditional_exit(rule.locations.last)
      end
    end

    def relay_exit(rule, child)
      @exit_values[rule.location] = @exit_values[child] if @exit_values.key?(child)
    end

    # Ruby 2.5 reads an if as void when a branch is, 2.6 when every branch
    # it has is, and 2.7 when it has both and both are.
    def relay_conditional(rule, body, tail)
      exits = [body, tail].compact.filter_map { |child| @exit_values[child] }
      return if exits.empty?

      branches = [body, tail].map { |child| child && (@exit_values[child]&.last || [false, false, false]) }
      present = branches.compact
      voids = [present.any?(&:first), present.all? { |void| void[1] }, branches.all? { |void| void && void[2] }]
      @exit_values[rule.location] = [exits.first.first, voids]
    end

    def report_conditional_exit(value)
      location, voids = @exit_values[value]
      return unless voids

      if voids[0] && !voids[1]
        report(:conditional_exit_value, location)
      elsif voids[1] && !voids[2]
        report(:missing_branch_exit_value, location)
      end
    end
  end
end
