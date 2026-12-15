# frozen_string_literal: true

require_relative "errors"
require_relative "keywords"
require_relative "lex_state"
require_relative "lexer"
require_relative "node"

module Syntrix
  class Actions
    Pattern = Struct.new(:names, :alternative)
    Context = Struct.new(:kind, :saved_argument, :numbered_count, :numbered_location, :nested_numbered_location, :saved_cmdarg, :it_location, :leaked_numbered_location, :returnable)
    ProtectedBody = Data.define(:body, :rescue_clause, :otherwise, :else_given, :ensure_body)
    RescueClause = Data.define(:body, :following)
    IDENTIFIER_RULE = /\A(?:user_variable|nonlocal_var): t(?:IDENTIFIER|FID|GVAR|IVAR|CVAR|CONSTANT)\z/
    VOID_VALUES = %i[return break next redo retry pattern_assignment].freeze
    ARGUMENT_SYMBOLS = %w[paren_args opt_paren_args command_args call_args].freeze
    KEYWORD_ARGUMENTS = %i[keyword_arguments association associations association_splat].freeze
    NON_SETTER_OPERATORS = %w[== === != <= >=].freeze
    LITERAL_KEYWORDS = %w[keyword__FILE__ keyword__LINE__ keyword__ENCODING__].freeze
    REGEXP_TOKEN = /\\u\{[^}]*\}?|\\.|\(\?#(?:\\.|[^)])*\)|\[\^?\]?|\{\d*(?:,\d+)?|./mn
    EXTENDED_REGEXP_TOKEN = /#[^\n]*|#{REGEXP_TOKEN}/mn
    REGEXP_COMMENT = /\(\?#(?:\\.|[^)])*\)/n
    REGEXP_PROPERTY = /\\(?:[pP]\{\^?([^}]*)\}|.)/mn
    HOST_PROFILE = VersionProfile.new(RUBY_VERSION)
    REGEXP_FRAGMENT_TOKEN = /\\(?:u\{[^}]*\}?|u\h{0,4}|x\h{0,2}|0[0-7]{0,2}|[2-7][0-7]{2}|M-(?:\\C-|\\c)?(?:\\.|[^\\])|C-(?:\\M-)?(?:\\.|[^\\])|c(?:\\M-)?(?:\\.|[^\\])|.)?|./mn
    REDUCTIONS = Ractor.make_shareable({
      reduce_program: [/\Aprogram: \$@ /],
      reduce_def_keyword: ["k_def: keyword_def"],
      reduce_def_name: ["def_name: fname"],
      reduce_defn_head: ["defn_head: k_def def_name"],
      reduce_defs_head: [/\Adefs_head: k_def singleton/],
      reduce_method_definition: [/\A(?:primary|arg|command_asgn): def[ns]_head\b|\Adef_endless_method_/],
      reduce_legacy_method_definition: [/\Aprimary: k_def /],
      reduce_singleton_class: [/\Aprimary: k_class tLSHFT/],
      reduce_class: [/\Aprimary: k_class/],
      reduce_module: [/\Aprimary: k_module/],
      reduce_block_body: [/\A(?:do_body|brace_body):/],
      reduce_lambda: [/\Alambda:/],
      reduce_legacy_parenthesized_argument: ["primary: tLPAREN_ARG $@ stmt $@ rparen"],
      reduce_command_args_nested: ["command_args: $@ call_args"],
      reduce_command_args: ["command_args: @ call_args"],
      reduce_begin_nested: [/\Aprimary: k_begin \$@ bodystmt k_end/],
      reduce_begin: ["primary: k_begin @ bodystmt k_end"],
      reduce_expr_value_do: [/\Aexpr_value_do:/],
      reduce_operator_method_name: ["fname: op"],
      reduce_symbol: [/\A(?:ssym|dsym):/],
      reduce_parenthesized_parameters: [/\Af_(?:paren_args|arglist): '\(' .* rparen\z/],
      reduce_unparenthesized_parameters: [/\Af_arglist: \S*[@] f_args term/],
      reduce_optional_parameter_list: ["f_opt_paren_args: none", "f_opt_paren_args: f_empty_arg", /\Af_larglist:/],
      reduce_forwarding_parameters: ["args_tail: args_forward"],
      reduce_lambda_forwarding_parameters: ["largs_tail: args_forward"],
      reduce_rest_parameter_list: [/\A(?:f_args|args-list_\w+): .*\bf_rest_arg\b/],
      reduce_keyword_parameters_tail: [/\A(?:args_tail|block_args_tail|args_tail_basic_\w+): f_(?:block_)?kwarg(?:_\w+)? /],
      reduce_optional_block_parameter: ["opt_f_block_arg: ',' f_block_arg"],
      reduce_anonymous_parameter: ["f_rest_arg: restarg_mark", "f_kwrest: kwrest_mark", "f_block_arg: blkarg_mark"],
      reduce_forwarding_arguments: [/\Aparen_args: .*\bargs_forward rparen\z/],
      reduce_anonymous_block_argument: ["block_arg: tAMPER"],
      reduce_block_argument: ["block_arg: tAMPER arg_value"],
      reduce_anonymous_rest_argument: ["args: tSTAR", "args: args ',' tSTAR", "arg_splat: tSTAR"],
      reduce_anonymous_keyword_argument: ["assoc: tDSTAR"],
      reduce_keyword_splat: ["assoc: tDSTAR arg_value"],
      reduce_label_association: ["assoc: tLABEL", "assoc: tLABEL arg_value"],
      reduce_association: ["assoc: arg_value tASSOC arg_value"],
      reduce_quoted_label_association: [/\Aassoc: tSTRING_BEG string_contents tLABEL_END /],
      append_association: ["assocs: assocs ',' assoc"],
      reduce_keyword_arguments: [/\A(?:call_args|opt_call_args): (?:args ',' )?assocs /],
      reduce_call_arguments: [/\Acall_args: /, /\Aopt_call_args: args ','\z/],
      reduce_index_assignment: [/\A(?!method_call:)\w+: primary_value '\[' opt_call_args rbracket(?: tOP_ASGN\b|\z)/],
      reduce_symbol_word: [/\Asymbol_list: symbol_list word\b/],
      reduce_call_with_block: [/\A(?:primary|command|block_call): .* (?:brace_block|cmd_brace_block|do_block)\z/],
      reduce_jump_with_arguments: [/\A(?:primary|command): (?:k_(?:return(?:_arg)?|yield|break_arg|next_arg)|keyword_(?:yield|break|next)) (?:'\(' )?(?:call|command)_args\b/],
      reduce_call: [/\A(?:method_call|command|block_call|block_command): .* (?:paren_args|opt_paren_args|command_args)\z/],
      assignment_target: [/\A(?:lhs|var_lhs|mlhs_node): (?:user_variable|keyword_variable|backref)\z/],
      reduce_attribute_target: [/\Amlhs_node: primary_value call_op t(?:IDENTIFIER|CONSTANT)\z/],
      reduce_scoped_constant_target: [/\A(?:lhs|mlhs_node): (?:primary_value tCOLON2|tCOLON3) tCONSTANT\z/],
      reduce_number_variable_alias: ["stmt: keyword_alias tGVAR tNTH_REF"],
      reduce_backref_operator_assignment: [/\A\w+: backref tOP_ASGN /],
      identifier: [IDENTIFIER_RULE, /\Abackref: t(?:NTH|BACK)_REF\z/, /\Akeyword_variable:/],
      reduce_variable_reference: ["var_ref: user_variable"],
      reduce_one_line_pattern: [/\Aexpr: arg (?:keyword_in|tASSOC) @ @ /],
      reduce_legacy_one_line_pattern: [/\Aexpr: arg (?:keyword_in|tASSOC) \$@ p_in_kwarg /],
      reduce_pattern_keyword_context: ["p_in_kwarg: "],
      reduce_pattern_key_table: ["p_pktbl: "],
      reduce_grouped_pattern_with_midrule: [/\Ap_expr_basic: t(LBRACE|LPAREN) @ /],
      reduce_grouped_pattern: [/\Ap_expr_basic: (?:p_const p_l(?:paren|bracket)|t(?:LBRACE|LPAREN) p_pktbl) /],
      reduce_pattern_variable: ["p_variable: tIDENTIFIER", "p_rest: tSTAR tIDENTIFIER"],
      reduce_pattern_keyword_rest: ["p_kwrest: kwrest_mark tIDENTIFIER"],
      reduce_pattern_rest_arguments: [/\Ap_args_tail: tSTAR tIDENTIFIER\b/],
      reduce_pattern_rest_after_head: [/\Ap_args: p_args_head tSTAR tIDENTIFIER\b/],
      reduce_alternative_pattern_with_midrule: ["p_alt: p_alt '|' $@ p_expr_basic"],
      reduce_alternative_pattern_begin: ["p_alt_begin: "],
      reduce_alternative_pattern_with_begin: ["p_alt: p_alt '|' p_alt_begin p_expr_basic"],
      reduce_alternative_pattern: ["p_alt: p_alt '|' p_expr_basic"],
      reduce_pinned_expression: ["p_expr_ref: '^' tLPAREN expr_value rparen"],
      reduce_pinned_variable: ["p_var_ref: '^' tIDENTIFIER"],
      reduce_quoted_pattern_key: ["p_kw_label: tSTRING_BEG string_contents tLABEL_END"],
      reduce_pattern_key: ["p_kw: p_kw_label p_expr", "p_kw: p_kw_label"],
      reduce_bad_parameter: [/\Af_bad_arg: t(CONSTANT|IVAR|GVAR|CVAR)\z/],
      reduce_lowercase_class_name: ["cname: tIDENTIFIER"],
      reduce_block_local_variable: ["bvar: tIDENTIFIER"],
      reduce_destructured_parameter: ["f_marg: f_norm_arg"],
      reduce_destructured_rest_parameter: [/\Af_margs: (?:f_marg_list ',' )?tSTAR f_norm_arg/],
      reduce_parameter_assignment: ["f_arg_asgn: f_norm_arg", "f_label: tLABEL"],
      reduce_named_rest_parameter: [/\A(?:f_rest_marg|f_kwrest|f_rest_arg|f_block_arg): \S+ (?:tIDENTIFIER|f_norm_arg)\z/],
      reduce_normal_parameter: ["f_norm_arg: tIDENTIFIER"],
      reduce_destructured_parameter_group: ["f_arg_item: tLPAREN f_margs rparen"],
      reduce_keyword_parameter: [/\Af_(?:block_)?kw(?:_\w+)?:/],
      reduce_keyword_parameter_list: [/\Af_(?:block_)?kwarg(?:_\w+)?: \w+ ',' \w+\z/],
      reduce_optional_parameter: [/\Af_(?:block_)?opt(?:_arg_value|_primary_value)?: f_arg_asgn /, "f_arg_item: f_arg_asgn"],
      reduce_block_parameter_definition: [/\Ablock_param_def:/],
      reduce_empty_regexp_contents: ["regexp_contents: "],
      reduce_regexp_contents: ["regexp_contents: regexp_contents string_content"],
      reduce_plain_string: ["string1: tSTRING_BEG string_contents tSTRING_END"],
      reduce_string_concatenation: ["string: string string1"],
      reduce_character_string: ["string: tCHAR"],
      compile_regexp: ["regexp: tREGEXP_BEG regexp_contents tREGEXP_END"],
      reduce_match_operator: ["arg: arg tMATCH arg"],
      reduce_value_expression: [/\A(?:primary_value|expr_value|arg_value|arg_rhs): \w+\z/],
      reduce_receiver_call: [/\Amethod_call: primary_value (?:call_op2? |tCOLON2 |'\[' )/],
      reduce_hash_literal: [/\Aprimary: tLBRACE /],
      reduce_statements: ["stmts: stmts terms stmt_or_begin"],
      reduce_literal: [/\Asimple_numeric:/, /\Aprimary: tLBRACK /, /\Aprimary: (?:strings|xstring|words|qwords|symbols|qsymbols)\z/],
      reduce_singleton: [/\Asingleton(?:_expr)?: '\(' /, "singleton: value_expr_singleton_expr"],
      reduce_logical_operator: ["arg: arg tANDOP arg", "arg: arg tOROP arg"],
      reduce_binary_operator: [/\Aarg: arg \S+ arg\z/],
      reduce_range: [/\A(?:arg|range_expr_arg): (?:arg tDOT[23]|tBDOT[23] arg)\z/, /\Arange_expr_arg: arg tDOT[23] arg\z/],
      reduce_negation: [/\A(?:arg|expr|endless_arg|endless_command): (?:'!'|keyword_not) /, /\Aprimary: keyword_not '\(' /],
      reduce_logical_keyword: ["expr: expr keyword_and expr", "expr: expr keyword_or expr"],
      reduce_embedded_expression: [/\Astring_content: tSTRING_DBEG/],
      reduce_embedded_variable: [/\Astring_content: tSTRING_DVAR/],
      reduce_string_contents: ["string_contents: string_contents string_content"],
      reduce_block_parameters: [/\Aopt_block_param(?:_def)?: block_param_def/],
      reduce_for_loop: [/\Aprimary: k_for\b/],
      reduce_while_loop: [/\Aprimary: k_(while|until)\b/, /\Astmt: stmt modifier_(while|until)\b/],
      reduce_case: [/\Aprimary: k_case\b/],
      reduce_end_block: [/\Astmt: (?:keyword_END|k_END)\b/],
      reduce_end_keyword: ["k_END: keyword_END lex_ctxt"],
      reduce_defined: [/\A(?:primary|arg): keyword_defined\b/],
      reduce_return_keyword: ["k_return: keyword_return"],
      reduce_jump: [/\A(?:primary|command|stmt): (?:k_(?:return(?:_arg)?|yield|break|next|redo|retry)|keyword_(?:yield|break|next|redo|retry))\b/],
      reduce_rescue_clause: [/\Aopt_rescue: (?:k_|keyword_)rescue\b/],
      reduce_ensure_clause: [/\Aopt_ensure: (?:k_|keyword_)ensure\b/],
      reduce_body_statement: [/\Abodystmt: compstmt(?:_stmts)? (?:lex_ctxt )?opt_rescue\b/],
      reduce_rescue_modifier: [/\A(?:stmt|command_rhs|arg_rhs): .* modifier_rescue /],
      reduce_conditional: [/\A(?:primary: k_(?:if|unless)|if_tail: k_elsif)\b/],
      reduce_else_clause: ["opt_else: k_else compstmt", "opt_else: k_else compstmt_stmts"],
      reduce_conditional_modifier: [/\Astmt: stmt modifier_(if|unless) expr_value\z/],
      reduce_ternary: [/\A(?:arg|ternary): arg '\?' /],
      reduce_newline_terminator: ["term: '\\n'"]
    })
    VALUE_OPERANDS = Ractor.make_shareable([
      [/\Avalue_expr_\w+: \w+\z/, :first],
      [/\Acommand_rhs: command_call\b/, :first],
      [/\Astmt: mlhs '=' (?:lex_ctxt )?command_call\z/, :last],
      [/\Aexpr: arg (?:tASSOC|keyword_in)\b/, :first],
      [/\A(?:arg|range_expr_arg): (?:arg t(?:DOT2|DOT3)(?: arg)?|t(?:BDOT2|BDOT3) arg)\z/, :arg],
      [/\A(?:arg|ternary): arg '\?' /, :first],
      [/\Aarg_rhs: arg modifier_rescue /, :first],
      [/\Acall_args: command\z/, :first],
      [/\A(?:arg|expr): (?:'!'|'~'|tUMINUS|tUPLUS|keyword_not) .*\b(?:arg|expr|command_call)\z/, :last]
    ])
    MIDRULES = Ractor.make_shareable({
      midrule_program: [/\Aprogram: \$@ /],
      midrule_method_name_list: [/\Astmt: keyword_alias/, /\Aundef_list:/],
      midrule_singleton_method_head: [/\Adefs_head:/],
      midrule_method_definition: [/\Aprimary: k_def fname /],
      midrule_singleton_method_definition: [/\Aprimary: k_def singleton /],
      midrule_expr_value_do: [/\Aexpr_value_do:/],
      midrule_loop_condition: [/\Aprimary: k_(?:for|while|until) .*\$@ expr_value do \$@ /],
      midrule_command_args: [/\Acommand_args:/],
      midrule_begin: [/\Aprimary: k_begin/],
      midrule_begin_block: [/\Astmt_or_begin: keyword_BEGIN\b/],
      midrule_parenthesized_argument: [/\Aprimary: tLPAREN_ARG/],
      midrule_singleton_expression: [/\Asingleton(?:_expr)?: '\('/],
      midrule_singleton_class: [/\Aprimary: k_class tLSHFT/],
      midrule_class_or_module: [/\Aprimary: k_(class|module)/],
      midrule_block_body: [/\A(?:brace_body|do_body):/],
      midrule_lambda: [/\Alambda:/],
      midrule_unparenthesized_parameters: [/\Af_arglist:/],
      midrule_default_value_start: [/\Af_eq:/],
      midrule_superclass: [/\Asuperclass:/],
      midrule_embedded_expression: [/\Astring_content: tSTRING_DBEG/],
      midrule_embedded_variable: [/\Astring_content: tSTRING_DVAR/],
      midrule_one_line_pattern: [/\Aexpr: arg (?:keyword_in|tASSOC) @ @ /],
      midrule_case_in_clause: [/\Ap_case_body: keyword_in @ @ /],
      midrule_legacy_case_in_clause: [/\Ap_case_body: keyword_in p_in_kwarg /],
      midrule_alternative_pattern: ["p_alt: p_alt '|' $@ p_expr_basic"],
      midrule_grouped_pattern: [/\Ap_expr_basic: t(?:LBRACE|LPAREN) @ /],
      midrule_hash_pattern: [/\Ap_expr_basic: tLBRACE p_pktbl /],
      midrule_else_clause: [/\Abodystmt: .* k_else \$@/]
    })

    class SemanticError < Error
      attr_reader :location

      def initialize(message, location)
        super(message)
        @location = location
      end
    end

    def initialize(lex_state:, scope:, profile:, path: "(source)", declarations: nil)
      @lex_state = lex_state
      @scope = scope
      @profile = profile
      @path = path
      @declarations = declarations
      @context = [Context.new(:top, nil, 0)]
      @patterns = []
      @pattern_keys = []
      # What depends only on a rule signature is kept for later checks in the
      # same Ractor.
      @reduction_handlers, @value_operands, @midrule_handlers, @symbols, @identifier_kinds =
        Ractor.current[:syntrix_action_caches] ||= Array.new(5) { {} }
      @block_passing_calls = {}.compare_by_identity
      @plain_strings = {}
      @string_edges = {}
    end

    def self.value_operands(signature)
      _, position = VALUE_OPERANDS.find { |matcher, _| matcher.match?(signature) }
      symbols = signature.split(" ").drop(1)
      case position
      when :first then [0]
      when :last then [symbols.size - 1]
      when :arg then symbols.each_index.select { |index| symbols[index] == "arg" }
      else []
      end.freeze
    end

    def self.handler(handlers, signature)
      handlers.find { |_, matchers| matchers.any? { |matcher| matcher === signature } }&.first
    end
    
    def call(rule)
      if rule.parent
        name = @midrule_handlers.fetch(rule.parent) { |parent| @midrule_handlers[parent] = Actions.handler(MIDRULES, parent) }
        __send__(name, rule) if name
      else
        operands = @value_operands.fetch(rule.signature) { |signature| @value_operands[signature] = Actions.value_operands(signature) }
        operands.each { |index| check_value(rule.values[index]) }
        name = @reduction_handlers.fetch(rule.signature) { |signature| @reduction_handlers[signature] = Actions.handler(REDUCTIONS, signature) }
        name ? __send__(name, rule) : default_value(rule)
      end
    end

    private

    attr_reader :lex_state, :scope, :profile

    def reduce_program(rule)
      if nested_command_stack?
        lex_state.change_stack(:cmdarg, :pop, 13252)
        lex_state.change_stack(:cond, :pop, 13253)
      else
        lex_state.change_stack(:cmdarg, :set, 11199, 0)
      end
      rule.values.last
    end

    def reduce_def_keyword(rule)
      lex_state.in_argdef = true
      rule.values.first
    end

    def reduce_def_name(rule)
      reserve_numbered_name(rule.values.first, rule.location)
      enter_scope(:method)
      rule.values.first
    end

    def reduce_defn_head(rule)
      rule.values.last || rule.locations.last.slice
    end

    def reduce_defs_head(rule)
      lex_state.state!(LexState::EXPR_ENDFN | LexState::EXPR_LABEL, rule.line + 7)
      name = rule.values.last || rule.locations.last.slice
      Node.new(:method_receiver, name, [rule.values[1]].grep(Node), rule.location)
    end

    def reduce_method_definition(rule)
      exit_scope
      values = rule.values
      receiver = values.first if values.first.is_a?(Node) && values.first.kind == :method_receiver
      if rule.signature.include?(" '=' ") && setter_name?(receiver ? receiver.value : values.first)
        raise SemanticError.new("setter method cannot be defined in an endless method definition", rule.locations.first)
      end
      body = receiver ? values.drop(1) : values
      if rule.signature.include?(" modifier_rescue ")
        body = [scoped_node(:rescue, rule.locations.last, body.last), *body[0...-1]]
      end
      scoped_node(:sequence, rule.location, receiver, scoped_node(:method, rule.location, *body))
    end

    def reduce_legacy_method_definition(rule)
      exit_scope
      receiver = rule.values[1] if rule.signature.start_with?("primary: k_def singleton")
      body = scoped_node(:method, rule.location, *rule.values[-3, 2])
      scoped_node(:sequence, rule.location, receiver, body)
    end

    def reduce_singleton_class(rule)
      exit_scope
      scope_with_header(:singleton_class, rule)
    end

    def reduce_class(rule)
      exit_scope
      scope_with_header(:class, rule)
    end

    def reduce_module(rule)
      exit_scope
      scope_with_header(:module, rule)
    end

    def reduce_block_body(rule)
      if !nested_command_stack?
        lex_state.change_stack(:cmdarg, :set, rule.line + 6, rule.values[1])
      elsif rule.signature.start_with?("do_body")
        lex_state.change_stack(:cmdarg, :pop, 4367)
      end
      exit_scope
      node(:block, rule)
    end

    def reduce_lambda(rule)
      lex_state.lpar_beg = rule.values[1]
      if nested_command_stack?
        lex_state.change_stack(:cmdarg, :pop, 4134)
      else
        lex_state.change_stack(:cmdarg, :set, rule.line, rule.values[symbols(rule).index("lambda_body") - 1])
        lex_state.change_stack(:cmdarg, :lexpop, rule.line)
      end
      exit_scope
      node(:block, rule)
    end

    def reduce_command_args_nested(rule)
      argument_closing = rule.lookahead&.symbol == "tLBRACE_ARG"
      lex_state.change_stack(:cmdarg, :pop, 3115) if argument_closing
      lex_state.change_stack(:cmdarg, :pop, 3116)
      lex_state.change_stack(:cmdarg, :push, 3117, 0) if argument_closing
      rule.values.last
    end

    def reduce_command_args(rule)
      lex_state.change_stack(:cmdarg, :set, 2544, rule.values.first)
      rule.values.last
    end

    def reduce_begin_nested(rule)
      lex_state.change_stack(:cmdarg, :pop, 3259)
      rule.values[2]
    end

    def reduce_begin(rule)
      lex_state.change_stack(:cmdarg, :set, 2691, rule.values[1])
      rule.values[2]
    end

    def reduce_expr_value_do(rule)
      rule.values[1]
    end

    def reduce_operator_method_name(rule)
      lex_state.state!(LexState::EXPR_ENDFN, 2562)
      rule.values.first
    end

    def reduce_symbol(rule)
      lex_state.state!(LexState::EXPR_END, rule.line + 2)
      name = rule.values[1]
      check_symbol(name, rule.location)
      name ||= rule.signature.start_with?("ssym:") ? rule.locations[1].slice : ""
      Node.new(:symbol, name.is_a?(String) ? name : nil, rule.values.grep(Node), rule.location)
    end

    def reduce_parenthesized_parameters(rule)
      add_forwarding_parameters if rule.signature.include?("args_forward")
      lex_state.state!(LexState::EXPR_BEG, rule.line + 6)
      lex_state.command_start = true
      lex_state.in_argdef = false
      default_value(rule)
    end

    def reduce_unparenthesized_parameters(rule)
      lex_state.in_kwarg = !!rule.values.first
      lex_state.in_argdef = false
      lex_state.state!(LexState::EXPR_BEG, 5516)
      lex_state.command_start = true
      rule.values[1]
    end

    def reduce_optional_parameter_list(rule)
      lex_state.in_argdef = false
      @context.last.numbered_count = -1 if rule.signature.start_with?("f_larglist: '('")
      default_value(rule)
    end

    def reduce_forwarding_parameters(rule)
      if profile.on?(:parser_rejects_forwarding_in_lambda_parameters) && lex_state.lpar_beg >= 0 &&
         [lex_state.lpar_beg, lex_state.lpar_beg + 1].include?(lex_state.paren_nest)
        reduce_lambda_forwarding_parameters(rule)
      end
      add_forwarding_parameters
      Node.new(:forwarding_parameters, nil, [], rule.location)
    end

    def reduce_lambda_forwarding_parameters(rule)
      raise SemanticError.new("unexpected ... in lambda argument", rule.location)
    end

    def reduce_rest_parameter_list(rule)
      tail = rule.values.last
      if tail.is_a?(Node) && tail.kind == :forwarding_parameters
        raise SemanticError.new("... after rest argument", tail.location)
      end
      default_value(rule)
    end

    def reduce_keyword_parameters_tail(rule)
      scope.declare("(null)", parameter: true)
      rule.values.drop(1).each { |name| scope.declare(name, parameter: true) if name.is_a?(String) }
      default_value(rule)
    end

    def reduce_optional_block_parameter(rule)
      rule.values.last
    end

    def reduce_anonymous_parameter(rule)
      name = { "restarg_mark" => "*", "kwrest_mark" => "**", "blkarg_mark" => "&" }.fetch(rule.signature.split.last)
      scope.declare(name, parameter: true)
      name
    end

    def reduce_forwarding_arguments(rule)
      require_forwarding("...", "unexpected ...", rule.location)
      block = Node.new(:block_pass, nil, [], rule.locations[-2])
      Node.new(:arguments, nil, [*rule.values.grep(Node), block], rule.location)
    end

    def reduce_anonymous_block_argument(rule)
      require_forwarding("&", "no anonymous block parameter", rule.location,
        separate: profile.on?(:forward_all_excludes_block_forwarding))
      Node.new(:block_pass, nil, [], rule.location)
    end

    def reduce_block_argument(rule)
      node(:block_pass, rule)
    end

    def reduce_anonymous_rest_argument(rule)
      require_forwarding("*", "no anonymous rest parameter", rule.locations.last, separate: true)
      default_value(rule)
    end

    def reduce_anonymous_keyword_argument(rule)
      require_forwarding("**", "no anonymous keyword rest parameter", rule.location, separate: true)
      node(:association_splat, rule)
    end

    def reduce_keyword_splat(rule)
      node(:association_splat, rule)
    end

    def reduce_label_association(rule)
      if rule.values.size == 1 && rule.values.first.end_with?("?", "!")
        raise SemanticError.new("identifier #{rule.values.first} is not valid to get", rule.location)
      end
      read_local(Node.new("tIDENTIFIER", rule.values.first, [], rule.location)) if rule.values.size == 1
      Node.new(:association, rule.values.first, rule.values.grep(Node), rule.location)
    end

    def reduce_association(rule)
      key = rule.values.first
      name = key.value if key.is_a?(Node) && key.kind == :symbol
      Node.new(:association, name, rule.values.grep(Node), rule.location)
    end

    def reduce_symbol_word(rule)
      check_symbol(rule.values[1], rule.locations[1])
      default_value(rule)
    end

    def reduce_quoted_label_association(rule)
      name = rule.values[1] || ""
      check_symbol(name, rule.locations[1])
      Node.new(:association, name.is_a?(String) ? name : nil, rule.values.grep(Node), rule.location)
    end

    def reduce_keyword_arguments(rule)
      values = rule.values.dup
      index = rule.signature.split[1] == "assocs" ? 0 : 2
      hash = values[index]
      values[index] = Node.new(:keyword_arguments, association_count(hash), [hash], rule.locations[index])
      scoped_node(:arguments, rule.location, *values)
    end

    def reduce_call_arguments(rule)
      node(:arguments, rule)
    end

    def reduce_index_assignment(rule)
      arguments = rule.values[2]
      if profile.on?(:parser_rejects_index_assignment_arguments) && arguments.is_a?(Node)
        if (keywords = argument_child(arguments, KEYWORD_ARGUMENTS))
          raise SemanticError.new("keyword arg given in index assignment", keywords.location)
        end
        if (block = argument_child(arguments, %i[block_pass]))
          raise SemanticError.new("block arg given in index assignment", block.location)
        end
      end
      default_value(rule)
    end

    def reduce_call_with_block(rule)
      symbols = symbols(rule)
      call = rule.values.first
      if (index = symbols.index { |symbol| ARGUMENT_SYMBOLS.include?(symbol) })
        passes_block = argument_child(rule.values[index], %i[block_pass])
      elsif call.is_a?(Node) && call.kind == :yield
        raise SemanticError.new("block given to yield", rule.locations.last)
      else
        passes_block = @block_passing_calls.key?(call)
      end
      raise SemanticError.new("both block arg and actual block given", rule.locations.last) if passes_block

      # parse.y v3_4_13:12925 command_add_block gives the block to the
      # argument of return, break, or next, which stays a void value.
      if call.is_a?(Node) && %i[return break next].include?(call.kind) &&
         profile.on?(:command_block_attaches_to_jump_argument)
        return Node.new(call.kind, call.value, rule.values.grep(Node), rule.location)
      end

      default_value(rule)
    end

    def reduce_jump_with_arguments(rule)
      if (block = argument_child(rule.values.grep(Node).last, %i[block_pass]))
        raise SemanticError.new("block argument should not be given", block.location)
      end
      reduce_jump(rule)
    end

    def reduce_call(rule)
      value = rule.signature.match?(/\Amethod_call: primary_value (?:call_op2? |tCOLON2 )/) ? reduce_receiver_call(rule) : default_value(rule)
      symbols = symbols(rule)
      arguments = rule.values[symbols.index { |symbol| ARGUMENT_SYMBOLS.include?(symbol) }]
      super_call = symbols.first == "keyword_super"
      if argument_child(arguments, %i[block_pass]) && !(super_call && profile.on?(:super_ignores_block_argument_conflict))
        @block_passing_calls[value] = true
      end
      value
    end

    def reduce_variable_reference(rule)
      reject_invalid_global(rule.values.first, "get")
      read_local(rule.values.first)
    end

    def reduce_one_line_pattern(rule)
      close_pattern(rule.values[2])
      one_line_pattern(rule)
    end

    def reduce_legacy_one_line_pattern(rule)
      close_pattern(rule.values[3])
      one_line_pattern(rule)
    end

    # Ruby 2.7 gives expr in pattern no value, like expr => pattern later.
    def one_line_pattern(rule)
      value = !rule.signature.start_with?("expr: arg tASSOC") && profile.on?(:one_line_in_pattern_has_value)
      node(value ? :match : :pattern_assignment, rule)
    end

    def reduce_pattern_keyword_context(rule)
      open_pattern(rule.line + 2, keys: false)
    end

    def reduce_pattern_key_table(rule)
      @pattern_keys << {}
      nil
    end

    def reduce_grouped_pattern_with_midrule(rule)
      @pattern_keys.pop
      lex_state.in_kwarg = rule.values[1] if rule.signature.start_with?("p_expr_basic: tLBRACE")
      default_value(rule)
    end

    def reduce_grouped_pattern(rule)
      @pattern_keys.pop
      lex_state.in_kwarg = rule.values[3] if rule.signature.start_with?("p_expr_basic: tLBRACE")
      default_value(rule)
    end

    def reduce_pattern_variable(rule)
      if rule.signature.start_with?("p_rest:") && !profile.on?(:pattern_checks_rest_variable_duplicates)
        declare_rest_pattern_local(rule.values.last, rule.locations.last)
      else
        declare_pattern_local(rule.values.last, rule.locations.last)
      end
      Node.new(:pattern_binding, rule.values.last, [], rule.locations.last)
    end

    def reduce_pattern_keyword_rest(rule)
      name = rule.values.last
      if profile.on?(:pattern_checks_captures_in_alternative_operand)
        declare_pattern_local(name, rule.locations.last)
      else
        reserve_numbered_name(name, rule.locations.last)
        scope.declare(name)
      end
      Node.new(:pattern_keyword_rest, name, [], rule.locations.last)
    end

    def reduce_pattern_rest_arguments(rule)
      name = rule.values[1]
      declare_rest_pattern_local(name, rule.locations[1])
      binding = Node.new(:pattern_binding, name, [], rule.locations[1])
      scoped_node(:sequence, rule.location, binding, rule.values[3])
    end

    def reduce_pattern_rest_after_head(rule)
      name = rule.values[2]
      declare_rest_pattern_local(name, rule.locations[2])
      binding = Node.new(:pattern_binding, name, [], rule.locations[2])
      scoped_node(:sequence, rule.location, rule.values[0], binding, rule.values[4])
    end

    def reduce_alternative_pattern_with_midrule(rule)
      pattern = @patterns.last
      if pattern.names.any?
        raise SemanticError.new("alternative pattern after variable capture", rule.locations[1])
      end
      pattern.alternative = false
      node(:pattern_alternative, rule)
    end

    def reduce_alternative_pattern_begin(rule)
      pattern = @patterns.last
      previous = pattern.alternative
      pattern.alternative = true
      previous
    end

    def reduce_alternative_pattern_with_begin(rule)
      if pattern_capture?(rule.values.first)
        raise SemanticError.new("alternative pattern after variable capture", rule.locations[1])
      end
      @patterns.last.alternative = rule.values[2]
      node(:pattern_alternative, rule)
    end

    def reduce_alternative_pattern(rule)
      node(:pattern_alternative, rule)
    end

    def reduce_pinned_expression(rule)
      node(:pattern_pin, rule)
    end

    def reduce_pinned_variable(rule)
      name = rule.values.last
      unless scope.defined?(name)
        raise SemanticError.new("#{name}: no such local variable", rule.locations.last)
      end
      default_value(rule)
    end

    def reduce_quoted_pattern_key(rule)
      name = rule.values[1]
      if name.is_a?(Node)
        raise SemanticError.new("symbol literal with interpolation is not allowed", rule.location)
      end
      check_symbol(name, rule.location)
      name || ""
    end

    def reduce_pattern_key(rule)
      name = rule.values.first
      if name.is_a?(String) && @pattern_keys.last
        if @pattern_keys.last.key?(name)
          raise SemanticError.new("duplicated key name", rule.locations.first)
        end
        @pattern_keys.last[name] = true
      end
      if rule.values.length == 1
        unless Lexer::IDENTIFIER.match(name.b)&.to_s == name.b && !/\A[A-Z]/.match?(name.b)
          raise SemanticError.new("key must be valid as local variables", rule.locations.first)
        end
        declare_pattern_local(name, rule.locations.first)
        return Node.new(:pattern_binding, name, [], rule.locations.first)
      end
      default_value(rule)
    end

    def reduce_bad_parameter(rule)
      kind = { "tCONSTANT" => "a constant", "tIVAR" => "an instance variable", "tGVAR" => "a global variable", "tCVAR" => "a class variable" }
      raise SemanticError.new("formal argument cannot be #{kind.fetch(rule.signature.split.last)}", rule.location)
    end

    def reduce_lowercase_class_name(rule)
      raise SemanticError.new("class/module name must be CONSTANT", rule.location)
    end

    def reduce_block_local_variable(rule)
      name = rule.values.first
      shadowed = validate_parameter(name, rule.location)
      scope.declare(name, parameter: true) unless shadowed
      name
    end

    def reduce_destructured_parameter(rule)
      name = rule.values.first
      scope.declare(name)
      name
    end

    def reduce_destructured_rest_parameter(rule)
      scope.declare(rule.values[symbols(rule).index("f_norm_arg")])
      default_value(rule)
    end

    def reduce_parameter_assignment(rule)
      reject_nonlocal_label(rule.values.first, rule.location) if rule.signature == "f_label: tLABEL"
      name = define_parameter(rule.values.first, rule.location, checked: rule.signature == "f_arg_asgn: f_norm_arg")
      @current_argument = name
      if rule.signature == "f_label: tLABEL"
        @context.last.numbered_count = -1
        lex_state.in_argdef = false
      end
      name
    end

    def reject_nonlocal_label(name, location)
      if name.end_with?("?", "!")
        raise SemanticError.new("formal argument must be local variable", location)
      elsif name.match?(/\A[[:upper:]]/)
        raise SemanticError.new("formal argument cannot be a constant", location)
      end
    end

    def reduce_named_rest_parameter(rule)
      define_parameter(rule.values.last, rule.locations.last)
    end

    def reduce_normal_parameter(rule)
      validate_parameter(rule.values.first, rule.location)
      @context.last.numbered_count = -1
      rule.values.first
    end

    def reduce_destructured_parameter_group(rule)
      scope.declare("(null)", parameter: true)
      rule.values[1]
    end

    def reduce_keyword_parameter(rule)
      @current_argument = nil
      lex_state.in_argdef = true
      Node.new(:keyword_parameters, 1, rule.values.grep(Node), rule.location)
    end

    def reduce_keyword_parameter_list(rule)
      left, _, right = rule.values
      Node.new(:keyword_parameters, left.value + right.value, [left, right], left.location)
    end

    def reduce_optional_parameter(rule)
      @current_argument = nil
      lex_state.in_argdef = true unless rule.signature == "f_arg_item: f_arg_asgn"
      default_value(rule)
    end

    def reduce_block_parameter_definition(rule)
      @context.last.numbered_count = -1
      @current_argument = nil
      lex_state.in_argdef = false
      default_value(rule)
    end

    def reduce_empty_regexp_contents(rule)
      []
    end

    def reduce_regexp_contents(rule)
      rule.values.first << rule.values.last
    end

    def reduce_match_operator(rule)
      check_value(rule.values.first)
      check_value(rule.values.last)
      left = rule.values.first
      if left.is_a?(Node) && left.kind == :regexp
        left.value&.names&.each do |name|
          next unless /\A[[:alpha:]_][[:alnum:]_]*\z/.match?(name)
          next if /\A[[:upper:]]/.match?(name) || Keywords::TABLES.fetch(profile.version).key?(name)

          reserve_numbered_name(name, left.location)
          scope.declare(name)
        end
      end
      node(:match, rule)
    end

    def reduce_value_expression(rule)
      value = rule.values.first
      check_value(value)
      value
    end

    def reduce_receiver_call(rule)
      Node.new(:receiver_call, rule.values.first, rule.values.grep(Node), rule.location)
    end

    def reduce_statements(rule)
      value = default_value(rule)
      return Node.new(:sequence, :statements, [value], rule.location) if rule.values.first.nil? && value.is_a?(Node)
      value.is_a?(Node) && value.kind == :sequence ? Node.new(:sequence, :statements, value.children, value.location) : value
    end

    def reduce_singleton(rule)
      parenthesized = rule.signature.match?(/\Asingleton(?:_expr)?: '\('/)
      lex_state.in_argdef = true if parenthesized && profile.on?(:singleton_clears_argument_definition)
      expression = rule.values[parenthesized ? 2 : 0]
      if profile.on?(:singleton_checks_last_expression)
        expression = expression.children.last while statements?(expression)
      else
        expression = appended_statements(expression)
      end
      if singleton_literal?(expression)
        raise SemanticError.new("can't define singleton method for literals", expression.location)
      end
      default_value(rule)
    end

    def reduce_hash_literal(rule)
      Node.new(:literal, :hash, rule.values.grep(Node), rule.location)
    end

    def reduce_literal(rule)
      node(:literal, rule)
    end

    def reduce_logical_operator(rule)
      check_value(rule.values.first)
      Node.new(:short_circuit, rule.values.first, rule.values.grep(Node), rule.location)
    end

    def reduce_binary_operator(rule)
      check_value(rule.values.first)
      check_value(rule.values.last)
      node(:operator, rule)
    end

    def reduce_range(rule)
      node(:operator, rule)
    end

    def reduce_negation(rule)
      node(:operator, rule)
    end

    def reduce_logical_keyword(rule)
      check_value(rule.values.first)
      Node.new(:short_circuit, rule.values.first, rule.values.grep(Node), rule.location)
    end

    def reduce_embedded_expression(rule)
      lex_state.change_stack(:cond, :pop, 5318)
      lex_state.change_stack(:cmdarg, :pop, 5319)
      lex_state.state!(rule.values[3], 5321)
      lex_state.lpar_beg = rule.values[4] if profile.on?(:interpolation_preserves_lambda_parenthesis)
      node(:interpolation, rule)
    end

    def reduce_embedded_variable(rule)
      node(:interpolation, rule)
    end

    def reduce_plain_string(rule)
      contents = rule.values[1]
      if contents.is_a?(Node)
        @string_edges[span(rule.location)] = @string_edges.delete(span(rule.locations[1]))
      else
        @plain_strings[span(rule.location)] = contents || ""
      end
      default_value(rule)
    end

    def reduce_character_string(rule)
      value = rule.values.first
      @plain_strings[span(rule.location)] = value if value.is_a?(String)
      default_value(rule)
    end

    # parse.y literal_concat joins the last literal part of a string with the
    # first literal part of the next one, and rejects incompatible encodings.
    def reduce_string_concatenation(rule)
      left, right = rule.locations.map { |location| string_edges(location) }
      if left && right
        if left[1] && right[0] && !Encoding.compatible?(left[1], right[0])
          raise SemanticError.new("string literal encodings differ (#{left[1].encoding.name} / #{right[0].encoding.name})", rule.location)
        end

        if left[2] && right[2]
          @plain_strings[span(rule.location)] = left[0] + right[0]
        else
          head = left[2] && right[0] ? left[0] + right[0] : left[0]
          tail = right[2] && left[1] ? left[1] + right[1] : right[1]
          @string_edges[span(rule.location)] = [head, tail, false]
        end
      end
      default_value(rule)
    end

    def reduce_string_contents(rule)
      previous, content = rule.values
      if content.is_a?(String) && !previous.is_a?(Node)
        append_string(previous, content, rule.location)
      else
        head, tail = @string_edges.delete(span(rule.locations[0])) || [previous, previous]
        tail = content.is_a?(String) ? append_string(tail&.dup, content, rule.location) : nil
        @string_edges[span(rule.location)] = [head, tail, false]
        default_value(rule)
      end
    end

    # [first literal part, last literal part, whether it has no interpolation]
    # of a string literal, a part being nil when interpolation takes its place.
    def string_edges(location)
      plain = @plain_strings[span(location)]
      plain ? [plain, plain, true] : @string_edges[span(location)]
    end

    def span(location) = location && [location.start_offset, location.end_offset]

    def reduce_block_parameters(rule)
      lex_state.command_start = true
      rule.values.first
    end

    def reduce_for_loop(rule)
      body = scoped_node(:block, rule.location, rule.values[1], rule.values[-2])
      iterable = rule.signature.include?("expr_value_do") ? rule.values[3] : rule.values[4]
      scoped_node(:sequence, rule.location, iterable, body)
    end

    def reduce_while_loop(rule)
      node(:loop, rule)
    end

    def reduce_case(rule)
      node(:case, rule)
    end

    def reduce_end_block(rule)
      local_table_context.returnable = rule.values.first if profile.on?(:method_leaks_return_permission)
      node(:block, rule)
    end

    # parse.y k_END saves the context that the END statement restores.
    def reduce_end_keyword(_rule) = local_table_context.returnable

    def reduce_defined(rule)
      node(:defined, rule)
    end

    def reduce_return_keyword(rule)
      if return_in_class?
        raise SemanticError.new("Invalid return in class/module body", rule.location)
      end
      rule.values.first
    end

    def reduce_jump(rule)
      kind = rule.signature.split(" ", 3)[1].sub(/\A(?:k_|keyword_)/, "").to_sym
      kind = kind.to_s.delete_suffix("_arg").to_sym
      node(kind, rule)
    end

    def reduce_rescue_clause(rule)
      body = rule.values[symbols(rule).index { |symbol| symbol.start_with?("compstmt") }]
      Node.new(:rescue, RescueClause.new(body, rule.values.last), rule.values.grep(Node), rule.location)
    end

    def reduce_ensure_clause(rule)
      Node.new(:ensure, rule.values[1], rule.values.grep(Node), rule.location)
    end

    def reduce_body_statement(rule)
      symbols = symbols(rule)
      rescue_clause = rule.values[symbols.index("opt_rescue")]
      ensure_clause = rule.values[symbols.index("opt_ensure")]
      handlers = [rescue_clause, ensure_clause].grep(Node)
      return rule.values.first if handlers.empty?

      else_index = symbols.index("opt_else") || symbols.index("k_else")&.then { |start| symbols.index.with_index { |symbol, index| index > start && symbol.start_with?("compstmt") } }
      otherwise = rule.values[else_index] if else_index
      else_given = symbols.include?("k_else") || (else_index && rule.locations[else_index].then { _1.start_offset < _1.end_offset })
      alternative = scoped_node(:rescue_else, rule.location, otherwise) if otherwise.is_a?(Node)
      parts = ProtectedBody.new(rule.values.first, rescue_clause, otherwise, else_given, ensure_clause&.value)
      Node.new(:protected_body, parts, [*handlers.reverse, rule.values.first, alternative].grep(Node), rule.location)
    end

    def reduce_rescue_modifier(rule)
      handler = rule.values.last
      rescue_body = Node.new(:rescue, RescueClause.new(handler, nil), [handler].grep(Node), rule.locations.last)
      parts = ProtectedBody.new(rule.values.first, rescue_body, nil, false, nil)
      Node.new(:protected_body, parts, [rescue_body, *rule.values[0...-1]].grep(Node), rule.location)
    end

    def reduce_conditional(rule)
      branches = rule.values[3, 2]
      branches = branches.reverse if rule.signature.start_with?("primary: k_unless")
      tail = rule.locations[4]
      conditional(rule, 1, *branches, [rule.values[3], tail.start_offset == tail.end_offset ? :missing : rule.values[4]])
    end

    def reduce_else_clause(rule)
      rule.values.last
    end

    def reduce_conditional_modifier(rule)
      branches = [rule.values.first, nil]
      branches = branches.reverse if rule.signature.include?("modifier_unless")
      conditional(rule, 2, *branches, [rule.values.first, :missing])
    end

    def reduce_ternary(rule)
      conditional(rule, 0, *rule.values.values_at(2, -1), rule.values.values_at(2, -1))
    end

    # compile.c from v3_3_0 compile_if leaves out a branch that a static
    # condition never takes, so compile errors inside it go unreported.
    def conditional(rule, index, taken, untaken, branches)
      children = rule.values.grep(Node)
      if profile.on?(:compile_skips_static_branches) && !(truth = branch_condition(rule.values[index], rule.locations[index])).nil?
        dead = truth ? untaken : taken
        children = children.map { |child| child.equal?(dead) ? Node.new(:dead_branch, nil, [child], child.location) : child }
      end
      Node.new(:conditional, branches, children, rule.location)
    end

    # Parentheses make a NODE_BLOCK, which only a single putobject makes
    # static. compile_if from v3_4_0 unwraps the outermost one.
    def branch_condition(node, location)
      return unless node.is_a?(Node)

      depth = location.source.bytes.byteslice(location.start_offset...node.location.start_offset).count("(")
      depth -= 1 if depth.positive? && profile.on?(:compile_unwraps_parenthesized_condition)
      depth.zero? ? static_condition(node) : static_statements(node)
    end

    # compile_branch_condition jumps without a test for these literals, and
    # for any condition that compiles to a single putobject.
    def static_condition(node)
      return unless node.is_a?(Node)

      text = node.location.source.bytes.byteslice(node.location.start_offset, 2)
      case node.kind
      when "keyword_true", "keyword__FILE__", "keyword__LINE__", "keyword__ENCODING__" then true
      when "keyword_false", "keyword_nil" then false
      when :symbol then true if node.children.empty?
      when :literal then true unless node.value == :hash || text.match?(/\A(?:`|%x|\[\*)/)
      when :block then true if text == "->"
      when :short_circuit then static_logical(node)
      when :sequence then static_statements(node) if node.value == :statements
      end
    end

    def static_logical(node)
      return unless node.children.size == 2

      left, right = node.children.map { |child| static_condition(child) }
      source = node.location.source.bytes
      operator = source.byteslice(node.children.first.location.end_offset...node.children.last.location.start_offset)
      if operator.match?(/&&|\band\b/)
        return false if left == false || right == false
        true if left && right
      else
        return true if left || right
        false if left == false && right == false
      end
    end

    def static_statements(node)
      *popped, last = flatten_statements(node)
      return unless popped.all? { |statement| silent_statement?(statement) }

      case last.kind
      when "keyword_true", "keyword__LINE__", "keyword__ENCODING__" then true
      when "keyword_false" then false
      when :symbol then true if last.children.empty?
      when :literal then true if last.location.source.bytes.byteslice(last.location.start_offset, 1).match?(/\A[-\d]/)
      when :sequence then static_statements(last) if last.value == :statements
      end
    end

    def flatten_statements(node) = statements?(node) ? node.children.flat_map { |child| flatten_statements(child) } : [node]

    def silent_statement?(node)
      return false unless node.is_a?(Node)

      droppable_literal?(node) || node.kind == "keyword_self" ||
        (node.kind == :literal && node.children.empty? && node.location.source.bytes.byteslice(node.location.start_offset, 1) == "[") ||
        (node.kind == :operator && node.children.all? { |child| droppable_literal?(child) })
    end

    def reduce_newline_terminator(rule)
      nil
    end

    def midrule_program(rule)
      lex_state.state!(LexState::EXPR_BEG, rule.line + 1)
      if nested_command_stack?
        lex_state.change_stack(:cmdarg, :push, 13211, 0)
        lex_state.change_stack(:cond, :push, 13212, 0)
      else
        lex_state.change_stack(:cmdarg, :set, 11178, 0)
      end
    end

    def midrule_method_name_list(rule)
      lex_state.state!(LexState::EXPR_FNAME | LexState::EXPR_FITEM, rule.line + 1)
    end

    def midrule_singleton_method_head(rule)
      lex_state.state!(LexState::EXPR_FNAME, 2095)
      lex_state.in_argdef = true
    end

    def midrule_method_definition(rule)
      enter_scope(:method) if rule.position == 2
    end

    def midrule_singleton_method_definition(rule)
      if rule.position == 3
        lex_state.state!(LexState::EXPR_FNAME, rule.line)
      elsif rule.position == 5
        lex_state.state!(LexState::EXPR_ENDFN | LexState::EXPR_LABEL, rule.line + 4)
        enter_scope(:method)
      end
    end

    def midrule_expr_value_do(rule)
      rule.position.zero? ? lex_state.change_stack(:cond, :push, 2125, 1) : lex_state.change_stack(:cond, :pop, 2125)
    end

    def midrule_loop_condition(rule)
      push = rule.parent.start_with?("primary: k_for") ? rule.position == 3 : rule.position == 1
      lex_state.change_stack(:cond, push ? :push : :pop, rule.line, 1)
    end

    def midrule_command_args(rule)
      unless nested_command_stack?
        saved = lex_state.bitstack(:cmdarg)
        lex_state.change_stack(:cmdarg, :push, 2539, 1)
        return saved
      end
      opened = %w<'(' tLPAREN tLPAREN_ARG '[' tLBRACK>.include?(rule.lookahead&.symbol)
      lex_state.change_stack(:cmdarg, :pop, 3098) if opened
      lex_state.change_stack(:cmdarg, :push, 3099, 1)
      lex_state.change_stack(:cmdarg, :push, 3100, 0) if opened
    end

    def midrule_begin(rule)
      if nested_command_stack?
        lex_state.change_stack(:cmdarg, :push, 3252, 0)
      else
        saved = lex_state.bitstack(:cmdarg)
        lex_state.change_stack(:cmdarg, :set, 2682, 0)
        saved
      end
    end

    def midrule_begin_block(rule)
      raise SemanticError.new("BEGIN is permitted only at toplevel", rule.locations.first)
    end

    def midrule_parenthesized_argument(rule)
      # Ruby 2.5 clears CMDARG before the statement and restores it after.
      if rule.parent == "primary: tLPAREN_ARG $@ stmt $@ rparen" && rule.position == 1
        saved = lex_state.bitstack(:cmdarg)
        lex_state.change_stack(:cmdarg, :set, rule.line, 0)
        return saved
      end
      lex_state.state!(LexState::EXPR_ENDARG, rule.line)
    end

    def reduce_legacy_parenthesized_argument(rule)
      lex_state.change_stack(:cmdarg, :set, rule.line, rule.values[1])
      rule.values[2]
    end

    def midrule_singleton_expression(rule)
      lex_state.state!(LexState::EXPR_BEG, rule.line)
      lex_state.in_argdef = false if profile.on?(:singleton_clears_argument_definition)
    end

    def midrule_singleton_class(rule)
      enter_scope(:singleton_class) if rule.position > 2
    end

    def midrule_class_or_module(rule)
      kind = rule.parent.start_with?("primary: k_class") ? :class : :module
      if in_method?
        raise SemanticError.new("#{kind} definition in method body", rule.locations.first)
      end
      enter_scope(kind)
    end

    def midrule_block_body(rule)
      enter_scope(:block, closed: false) if rule.position.zero?
      block_stack(rule)
    end

    def midrule_lambda(rule)
      if rule.position == 1
        enter_scope(:block, closed: false)
        previous = lex_state.lpar_beg
        lex_state.lpar_beg = lex_state.paren_nest
        previous
      elsif rule.position == rule.parent.split(" ").index("lambda_body") - 2
        return lex_state.change_stack(:cmdarg, :push, 4126, 0) if nested_command_stack?

        saved = lex_state.bitstack(:cmdarg)
        lex_state.change_stack(:cmdarg, :set, rule.line, 0)
        saved
      end
    end

    def midrule_unparenthesized_parameters(rule)
      was_kwarg = lex_state.in_kwarg
      lex_state.in_kwarg = true
      lex_state.in_argdef = true
      lex_state.state!(lex_state.state | LexState::EXPR_LABEL, 5508)
      was_kwarg
    end

    def midrule_default_value_start(rule)
      lex_state.in_argdef = false
    end

    def midrule_superclass(rule)
      lex_state.state!(LexState::EXPR_BEG, 5465)
      lex_state.command_start = true
    end

    def midrule_embedded_expression(rule)
      case rule.position
      when 1
        lex_state.change_stack(:cmdarg, :push, 5296, 0)
        lex_state.change_stack(:cond, :push, 5297, 0)
      when 3
        state = lex_state.state
        lex_state.state!(LexState::EXPR_BEG, 5306)
        state
      when 4
        if profile.on?(:interpolation_preserves_lambda_parenthesis)
          previous = lex_state.lpar_beg
          lex_state.lpar_beg = -1
          previous
        end
      end
    end

    def midrule_embedded_variable(rule)
      lex_state.state!(LexState::EXPR_BEG, 5283)
    end

    def midrule_one_line_pattern(rule)
      open_pattern(rule.line + 2) if rule.position == 2
    end

    def midrule_case_in_clause(rule)
      open_pattern(rule.line + 1) if rule.position == 1
      close_position = rule.parent.start_with?("p_case_body: keyword_in @ @ @ ") ? 6 : 5
      close_pattern(rule.values[1]) if rule.position == close_position
    end

    def midrule_legacy_case_in_clause(rule)
      close_pattern(rule.values[1])
    end

    def midrule_alternative_pattern(rule)
      @patterns.last.alternative = true
    end

    def midrule_grouped_pattern(rule)
      @pattern_keys << {}
      previous = lex_state.in_kwarg
      lex_state.in_kwarg = false if rule.parent.start_with?("p_expr_basic: tLBRACE")
      previous
    end

    def midrule_hash_pattern(rule)
      previous = lex_state.in_kwarg
      lex_state.in_kwarg = false
      previous
    end

    def midrule_else_clause(rule)
      return unless rule.parent.split(" ")[rule.position] == "k_else"

      raise SemanticError.new("else without rescue is useless", rule.locations.last) unless rule.values[-2]
    end

    def enter_scope(kind, closed: true)
      context = Context.new(kind, nil, 0)
      if kind == :method
        context.saved_argument = @current_argument
        @current_argument = nil
      end
      if closed
        if nested_command_stack?
          @lex_state.change_stack(:cmdarg, :push, 13211, 0)
          @lex_state.change_stack(:cond, :push, 13212, 0)
        else
          context.saved_cmdarg = @lex_state.bitstack(:cmdarg)
          @lex_state.change_stack(:cmdarg, :set, 11178, 0)
        end
      end
      scope.push(closed: closed)
      @context << context
    end

    def exit_scope
      context = @context.pop
      scope.pop
      @current_argument = context.saved_argument if context.kind == :method
      leak_numbered_parameter if context.kind == :method && profile.on?(:method_leaks_numbered_parameter_to_block)
      # parse.y v3_4_13 restore_defun leaves cant_return cleared by the def.
      local_table_context.returnable = true if context.kind == :method && profile.on?(:method_leaks_return_permission)
      if context.kind == :block
        heal_leaked_numbered_parameter if @context.last.numbered_count.positive?
        @context.last.nested_numbered_location ||= context.numbered_location
      elsif nested_command_stack?
        @lex_state.change_stack(:cmdarg, :pop, 13252)
        @lex_state.change_stack(:cond, :pop, 13253)
      else
        @lex_state.change_stack(:cmdarg, :set, 11199, context.saved_cmdarg)
      end
    end

    def nested_command_stack? = profile.on?(:parser_uses_nested_command_stack)

    # parse.y v3_2_11:2070 saves the numbered parameters of the enclosing
    # block when a def starts, but restore_defun puts them back into the
    # method's own local table. The block then keeps its first numbered
    # parameter as if an outer block had used it.
    def leak_numbered_parameter
      block = @context.last
      return unless block.kind == :block

      block.nested_numbered_location = nil
      return if outer_numbered_block

      table = local_table_context
      table.leaked_numbered_location ||= block.numbered_location
    end

    def heal_leaked_numbered_parameter
      local_table_context.leaked_numbered_location = nil
    end

    def local_table_context = @context.reverse_each.find { |frame| frame.kind != :block }

    def outer_numbered_block = @context.reverse_each.drop(1).take_while { |frame| frame.kind == :block }.find(&:numbered_location)

    def argument_child(arguments, kinds)
      return unless arguments.is_a?(Node) && arguments.kind == :arguments

      arguments.children.find { |child| kinds.include?(child.kind) }
    end

    def check_symbol(name, location)
      return unless name.is_a?(String) && !name.valid_encoding?

      raise SemanticError.new("invalid symbol", location)
    end

    def statements?(node) = node.is_a?(Node) && node.kind == :sequence && node.value == :statements

    # parse.y v3_2_11 block_append drops a leading literal statement, so a
    # list of statements is only its last one while every statement before
    # it is such a literal. `stmts: none` starts the list with an empty
    # begin, which block_append keeps.
    def appended_statements(node)
      return node unless statements?(node)
      return node if node.children.size == 1

      head, tail = node.children
      head = appended_statements(head)
      droppable_literal?(head) ? tail : node
    end

    def droppable_literal?(node)
      case node.kind
      when :symbol, :regexp then node.children.empty?
      when :literal
        location = node.location
        node.children.empty? && !location.source.bytes.byteslice(location.start_offset, 2).match?(/\A(?:\[|`|%[wWiIx])/)
      else %w[keyword_nil keyword_self keyword_true keyword_false keyword__FILE__ keyword__LINE__ keyword__ENCODING__].include?(node.kind)
      end
    end

    def singleton_literal?(node)
      return false unless node.is_a?(Node)

      case node.kind
      when :literal then node.value != :hash
      when :regexp then true
      when :symbol then node.children.empty? || profile.on?(:singleton_rejects_interpolated_symbols)
      else LITERAL_KEYWORDS.include?(node.kind)
      end
    end

    def setter_name?(name)
      name.is_a?(String) && name.end_with?("=") && !NON_SETTER_OPERATORS.include?(name)
    end

    def block_stack(rule)
      is_do = rule.parent.start_with?("do_body")
      if !nested_command_stack? && rule.position == 1
        previous = @lex_state.bitstack(:cmdarg)
        @lex_state.change_stack(:cmdarg, :set, rule.line, 0)
        return is_do ? previous : previous >> 1
      end
      return unless is_do && nested_command_stack?

      position = if rule.parent.include?("max_numparam")
        0
      elsif rule.parent.start_with?("do_body: @ $@")
        1
      else
        2
      end
      @lex_state.change_stack(:cmdarg, :push, rule.line + 1, 0) if rule.position == position
    end

    def in_method?
      @context.reverse_each.find { |context| context.kind != :block }.kind == :method
    end

    def return_in_class?
      return false if @context.last.returnable

      kind = @context.last.kind
      return true if %i[class module].include?(kind)
      return false unless kind == :singleton_class

      return false unless profile.on?(:parser_rejects_return_in_singleton_class)

      @context[0...-1].reverse_each.find { |context| context.kind != :block }.kind != :method
    end

    def require_forwarding(name, message, location, separate: false)
      if !scope.defined_in_closed_scope?(name) || (separate && scope.defined_in_closed_scope?("..."))
        raise SemanticError.new(message, location)
      end

      if profile.on?(:forwarding_reports_block_conflicts) && scope.defined_in_block?(name)
        kind = { "&" => "block", "*" => "rest", "**" => "keyword rest" }[name]
        raise SemanticError.new("anonymous #{kind} parameter is also used within block", location) if kind
      end
    end

    def add_forwarding_parameters
      scope.declare("*", parameter: true)
      scope.declare("**", parameter: true) if profile.on?(:forward_all_registers_keyword_rest)
      scope.declare("&", parameter: true)
      scope.declare("...", parameter: true)
    end

    def check_value(value)
      exit_node = profile.on?(:compile_allows_conditional_exit_values) ? void_node(value) : legacy_void_node(value)
      raise SemanticError.new("void value expression", exit_node.location) if exit_node
    end

    def void_node(value)
      sources = [value]
      first_exit = nil
      until sources.empty?
        current = sources.pop
        return unless current.is_a?(Node)

        case current.kind
        when *VOID_VALUES then first_exit ||= current
        when :conditional
          branches = current.value
          # Ruby 2.6 value_expr_check follows the other branch of an if
          # without one.
          branches -= [:missing] unless profile.on?(:value_expr_reads_missing_branch_as_value)
          sources.concat(branches.reverse)
        when :sequence then sources << current.children.last
        when :short_circuit then sources << current.value
        when :protected_body
          found = void_protected_body(current.value) or return
          first_exit ||= found
        else return
        end
      end
      first_exit
    end

    def legacy_void_node(value)
      sources = [value]
      first_exit = nil
      until sources.empty?
        current = sources.pop
        next unless current.is_a?(Node)

        case current.kind
        when *VOID_VALUES then first_exit ||= current
        when :conditional then sources.concat(current.value.reverse)
        when :sequence then sources << current.children.last
        when :short_circuit then sources << current.value
        end
      end
      first_exit
    end

    def void_protected_body(parts)
      return unless profile.on?(:value_expr_checks_rescue_and_ensure)

      head = parts.rescue_clause ? void_rescue(parts) : void_node(parts.body)
      head || void_node(parts.ensure_body)
    end

    def void_rescue(parts)
      found = void_node(parts.body) or return
      clause = parts.rescue_clause
      while clause
        unless void_node(clause.value.body)
          found = nil
          break
        end
        clause = clause.value.following
      end
      return found unless parts.else_given

      (otherwise = void_node(parts.otherwise)) && (found || otherwise)
    end

    def open_pattern(line, keys: true)
      lex_state.state!(LexState::EXPR_BEG | LexState::EXPR_LABEL, line)
      lex_state.command_start = false
      previous = lex_state.in_kwarg
      lex_state.in_kwarg = true
      @patterns << Pattern.new({}, false)
      @pattern_keys << {} if keys
      previous
    end

    def close_pattern(previous)
      @pattern_keys.pop
      @patterns.pop
      @lex_state.in_kwarg = previous
    end

    def declare_rest_pattern_local(name, location)
      reserve_numbered_name(name, location)
      scope.declare(name)
    end

    def declare_pattern_local(name, location)
      if (pattern = @patterns.last) && !name.start_with?("_")
        raise SemanticError.new("duplicated variable name", location) if pattern.names.key?(name)
        raise SemanticError.new("variable capture in alternative pattern", location) if pattern.alternative

        pattern.names[name] = true
      end
      reserve_numbered_name(name, location)
      scope.declare(name)
    end

    def pattern_capture?(value)
      pending = [value]
      until pending.empty?
        node = pending.pop
        next unless node.is_a?(Node)
        case node.kind
        when :pattern_binding, :pattern_keyword_rest
          return true unless node.value.start_with?("_")
        when :sequence
          pending.concat(node.children)
        end
      end
      false
    end

    def compile_regexp(rule)
      fragments, options = rule.values[1, 2]
      fragments = fragments.map { |fragment| folded_string(fragment) || fragment }
      children = fragments.grep(Node)
      regexp = if children.empty?
        body = fragments.reduce(nil) { |previous, fragment| append_string(previous, fragment, rule.location) } || +""
        build_regexp(encode_regexp(body, options, rule), options & 0xff)
      else
        check_regexp_fragments(fragments, options, rule)
        nil
      end
      Node.new(:regexp, regexp, children, rule.location)
    rescue RegexpError => error
      raise SemanticError.new(error.message, rule.location)
    end

    def encode_regexp(body, options, rule)
      explicit = { 101 => Encoding::EUC_JP, 115 => Encoding::Windows_31J, 117 => Encoding::UTF_8 }.fetch((options >> 8) & 0xff, nil)
      if explicit || (options & Regexp::NOENCODING) != 0
        encoding = explicit || Encoding::BINARY
        if !body.ascii_only? && encoding != body.encoding
          name = ((options >> 8) & 0xff).chr
          name = "n" unless explicit
          raise SemanticError.new("regexp encoding option '#{name}' differs from source encoding '#{body.encoding.name}'", rule.location)
        end
        body.force_encoding(encoding)
      elsif body.encoding == Encoding::US_ASCII
        # parse.y reg_fragment_setenc reads a US-ASCII source as ASCII-8BIT.
        body.force_encoding(Encoding::BINARY)
      end
      body
    end

    # parse.y reg_fragment_check runs rb_reg_preprocess on each literal part
    # of a dynamic regexp, which reads only its escapes and multibyte
    # characters. The host Regexp compiles a copy that keeps just those.
    def check_regexp_fragments(fragments, options, rule)
      fragments.chunk_while { |left, right| !left.is_a?(Node) && !right.is_a?(Node) }.each do |run|
        next if run.first.is_a?(Node)

        body = run.reduce(nil) { |previous, fragment| append_string(previous, fragment, rule.location) }
        skeleton = body.b.gsub(REGEXP_FRAGMENT_TOKEN) do |token|
          if token.start_with?("\\")
            token.match?(/\A\\(?:0|[2-7][0-7]{2}|x|u|M-.|C-.|c.)/mn) ? token : "a"
          else
            token.getbyte(0) < 128 ? "a" : token
          end
        end
        verbose = $VERBOSE
        $VERBOSE = nil
        begin
          Regexp.new(encode_regexp(skeleton.force_encoding(body.encoding), options, rule), options & 0xff)
        rescue RegexpError => error
          raise RegexpError, error.message.sub(skeleton) { body }
        ensure
          $VERBOSE = verbose
        end
      end
    end

    # parse.y new_evstr keeps a plain string literal as a string node, which
    # literal_concat folds into the regexp source.
    def folded_string(fragment)
      return unless fragment.is_a?(Node) && fragment.kind == :interpolation

      inner = fragment.children.first
      return unless fragment.children.size == 1 && inner.kind == :literal

      @plain_strings[[inner.location.start_offset, inner.location.end_offset]]
    end

    def build_regexp(body, options)
      if oversized_interval?(body, options.anybits?(Regexp::EXTENDED))
        raise RegexpError, "too big number for repeat range: /#{body}/"
      end
      names = commented_group_names(body)
      unless names.empty?
        unless profile.on?(:regexp_drops_comment_in_group_name)
          name = body.b.byteslice(names.first.first..)
          name = name.gsub(REGEXP_COMMENT, "(?#)") if profile.on?(:regexp_empties_comment_in_group_name)
          raise RegexpError, "invalid group name <#{name}>: /#{body}/"
        end

        body = names.reverse.reduce(body.b) do |source, (start, length)|
          source.byteslice(0, start) + source.byteslice(start, length).gsub(REGEXP_COMMENT, "") + source.byteslice(start + length..)
        end.force_encoding(body.encoding)
      end

      verbose = $VERBOSE
      $VERBOSE = nil
      compiled = check_unicode_properties(body)
      begin
        Regexp.new(compiled, options)
      rescue RegexpError => error
        raise if compiled.equal?(body)

        raise RegexpError, error.message.b.sub("/#{compiled.b}/") { "/#{body.b}/" }
      end
    ensure
      $VERBOSE = verbose
    end

    # Onigmo learns property names with each Unicode update. The host Regexp
    # reads a name the target knows and the host does not as Any.
    def check_unicode_properties(body)
      replaced = body.b.gsub(REGEXP_PROPERTY) do |token|
        name = Regexp.last_match(1)
        next token unless name
        raise RegexpError, "invalid character property name {#{name}}: /#{body}/" unless profile.unicode_property?(name)

        HOST_PROFILE.unicode_property?(name) ? token : token.sub(name, "Any")
      end
      replaced == body.b ? body : replaced.force_encoding(body.encoding)
    end

    # Onigmo in Ruby 3.3 and 3.4 aborts the process on an empty alternative
    # before an oversized interval, as in /|{100001}/. Onigmo rejects every
    # interval number above 100,000, so Syntrix rejects one before Regexp.new.
    # ponytail: a comment in extended mode is skipped to the end of the line
    # even inside a character class, where # is literal.
    def oversized_interval?(body, extended)
      depth = 0
      body.b.scan(extended ? EXTENDED_REGEXP_TOKEN : REGEXP_TOKEN) do |token|
        if token.start_with?("[")
          depth += 1
        elsif token == "]"
          depth -= 1 if depth.positive?
        elsif depth.zero? && token.start_with?("{") && token.scan(/\d+/).any? { |number| number.to_i > 100_000 }
          return true
        end
      end
      false
    end

    # Ruby 3.2 drops regexp comments before Onigmo reads a group name. Other
    # versions reject a name that holds a comment, and read it to the end of
    # the pattern; from 3.3 the comments in it are emptied first.
    def commented_group_names(body)
      depth = 0
      offset = 0
      names = []
      body.b.scan(REGEXP_TOKEN) do |token|
        start = offset
        offset += token.bytesize
        if token.start_with?("[")
          depth += 1
        elsif token == "]"
          depth -= 1 if depth.positive?
        elsif depth.zero? && (opener = body.b.byteslice(start, 4)[/\A(?:\(\?<(?![=!])|\(\?'|\\[kg][<'])/])
          name = body.b.byteslice(start + opener.bytesize..)[/\A[^>']*/]
          names << [start + opener.bytesize, name.bytesize] if name.include?("(?#")
        end
      end
      names
    end

    def append_string(previous, content, location)
      previous ? previous.concat(content) : content.dup
    rescue Encoding::CompatibilityError
      raise SemanticError.new("string literal encodings differ (#{previous.encoding.name} / #{content.encoding.name})", location)
    end

    def define_parameter(name, location, checked: false)
      return name unless name.is_a?(String)

      validate_parameter(name, location) unless checked
      scope.declare(name, parameter: true)
      name
    end

    def validate_parameter(name, location)
      reserve_numbered_name(name, location)
      defined_here = scope.defined_here?(name)
      if !name.start_with?("_") && defined_here
        raise SemanticError.new("duplicated argument name", location)
      end
      return false if defined_here || !scope.defined?(name)

      scope.declare(name, parameter: true)
      true
    end

    def reserve_numbered_name(name, location)
      return unless profile.on?(:lexer_rejects_numbered_names)
      return unless name.is_a?(String) && profile.numbered_parameter?(name)

      raise SemanticError.new("#{name} is reserved for numbered parameter", location)
    end

    def read_local(node)
      return node unless node.is_a?(Node) && node.kind == "tIDENTIFIER"

      context = @context.last
      name = node.value
      if @current_argument == name && profile.on?(:lexer_rejects_circular_argument_references)
        raise SemanticError.new("circular argument reference - #{name}", node.location)
      end
      return read_implicit_it(context, node) if name == "it"
      return node unless context.kind == :block && profile.numbered_parameter?(name)
      # Ruby 2.7 declares a variable named _1 and reads it as that variable.
      variable = !profile.on?(:lexer_rejects_numbered_names) && scope.defined?(name)
      if context.numbered_count == -1 && !variable
        raise SemanticError.new("ordinary parameter is defined", node.location)
      end

      outer = outer_numbered_block
      leaked = local_table_context.leaked_numbered_location
      if (used = leaked || outer&.numbered_location || context.nested_numbered_location)
        block = leaked || outer ? "outer" : "inner"
        message = if profile.on?(:parser_rewords_numbered_parameter_errors)
          "numbered parameter is already used in #{block} block\n#{@path}:#{used.start_line}: numbered parameter is already used here"
        else
          "numbered parameter is already used in\n#{@path}:#{used.start_line}: #{block} block here"
        end
        raise SemanticError.new(message, node.location)
      end
      return node if variable
      if (used = context.it_location)
        message = if profile.on?(:parser_rewords_numbered_parameter_errors)
          "numbered parameters are not allowed when 'it' is already used\n#{@path}:#{used.start_line}: 'it' is already used here"
        else
          "'it' is already used in\n#{@path}:#{used.start_line}: current block here"
        end
        raise SemanticError.new(message, node.location)
      end

      index = name.getbyte(1) - 48
      (context.numbered_count + 1).upto(index) { |number| scope.declare("_#{number}", parameter: true) }
      context.numbered_count = [context.numbered_count, index].max
      context.numbered_location ||= node.location
      node
    end

    def read_implicit_it(context, node)
      return node unless context.kind == :block && profile.on?(:parser_has_implicit_it) && !scope.defined?("it")

      if (used = context.numbered_location)
        message = if profile.on?(:parser_rewords_numbered_parameter_errors)
          "'it' is not allowed when a numbered parameter is already used\n#{@path}:#{used.start_line}: numbered parameter is already used here"
        else
          "numbered parameter is already used in\n#{@path}:#{used.start_line}: current block here"
        end
        raise SemanticError.new(message, node.location)
      end
      raise SemanticError.new("ordinary parameter is defined", node.location) if context.numbered_count == -1

      context.it_location ||= node.location
      node
    end

    def identifier(rule)
      kind = @identifier_kinds[rule.signature] ||= rule.signature.split(" ", 2).last.freeze
      Node.new(kind, rule.values.first, [], rule.location)
    end

    def reduce_attribute_target(rule)
      if rule.locations[1].slice == "&." && profile.on?(:parser_rejects_safe_navigation_in_multiple_assignment)
        raise SemanticError.new("&. inside multiple assignment destination", rule.locations[1])
      end
      default_value(rule)
    end

    def reduce_scoped_constant_target(rule)
      raise SemanticError.new("dynamic constant assignment", rule.location) if in_method?

      default_value(rule)
    end

    def reduce_backref_operator_assignment(rule)
      target = rule.values.first
      raise SemanticError.new("Can't set variable #{target.value}", target.location)
    end

    # Before Ruby 3.3, the lexer accepts names such as $00, and only reading
    # or assigning one is an error.
    def reject_invalid_global(node, access)
      return unless node.is_a?(Node) && node.kind == "tGVAR" && node.value.match?(/\A\$0./m)

      raise SemanticError.new("identifier #{node.value} is not valid to #{access}", node.location)
    end

    def reduce_number_variable_alias(rule)
      raise SemanticError.new("can't make alias for the number variables", rule.locations.last)
    end

    def assignment_target(rule)
      target = rule.values.first
      return target unless target.is_a?(Node)

      name = target.value
      reject_invalid_global(target, "set")
      case target.kind
      when "tIDENTIFIER"
        context = @context.last
        if context.kind == :block && context.numbered_count.positive? && profile.numbered_parameter?(name)
          raise SemanticError.new("Can't assign to numbered parameter #{name}", target.location)
        end
        if !scope.defined?(name) || (context.kind == :block && profile.on?(:parser_reserves_numbered_names_in_blocks))
          reserve_numbered_name(name, target.location)
        end
        scope.declare(name)
        read_local(target) if rule.signature.start_with?("var_lhs:")
      when "tNTH_REF", "tBACK_REF" then raise SemanticError.new("Can't set variable #{name}", target.location)
      when "tCONSTANT"
        raise SemanticError.new("dynamic constant assignment", target.location) if in_method?
      when /\Akeyword_/
        message = name == "self" ? "Can't change the value of self" : "Can't assign to #{name}"
        raise SemanticError.new(message, target.location)
      end
      target
    end

    def node(kind, rule)
      scoped_node(kind, rule.location, *rule.values)
    end

    def append_association(rule)
      left, _, right = rule.values
      if right.kind == :association_splat
        value = right.children.first
        if value&.kind == :literal && value.value == :hash
          right = value.children.first
          return left unless right
        end
      end
      left_count = association_count(left)
      right_count = association_count(right)
      count = left_count + right_count if left_count && right_count
      Node.new(:associations, count, [left, right], rule.location)
    end

    def association_count(node)
      case node.kind
      when :association then 1 if node.value
      when :associations then node.value
      end
    end

    def scope_with_header(kind, rule)
      @declarations << Declaration.new(kind, rule.location) if @declarations
      body = scoped_node(kind, rule.locations[-2], rule.values[-2])
      scoped_node(:sequence, rule.location, *rule.values[0...-2], body)
    end

    def scoped_node(kind, location, *values)
      Node.new(kind, nil, values.grep(Node), location)
    end

    def symbols(rule) = @symbols[rule.signature] ||= rule.signature.split(" ").drop(1).freeze

    def default_value(rule)
      values = rule.values
      return values.first if values.size <= 1

      first = values.index { |value| value.is_a?(Node) }
      return unless first
      return values[first] if values.rindex { |value| value.is_a?(Node) } == first

      Node.new(:sequence, nil, values.grep(Node), rule.location)
    end
  end
end
