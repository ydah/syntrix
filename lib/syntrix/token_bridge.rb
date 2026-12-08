# frozen_string_literal: true

module Syntrix
  class TokenBridge
    Token = Data.define(:candidates, :type, :location)

    class UnmappedToken < Error
      attr_reader :code, :location

      def initialize(code, token, message)
        @code = code
        @location = token.location
        super(message)
      end
    end

    MAP = Ractor.make_shareable({
      AMPERSAND: ["'&'"], AMPERSAND_AMPERSAND: %w[tANDOP], AMPERSAND_DOT: %w[tANDDOT],
      BACK_REFERENCE: %w[tBACK_REF], BACKTICK: ["tXSTRING_BEG", "'`'"], BANG: ["'!'"],
      BANG_EQUAL: %w[tNEQ], BANG_TILDE: %w[tNMATCH],
      BRACE_LEFT: ["'{'", "tLBRACE_ARG"], BRACE_LEFT_ARGUMENT: %w[tLBRACE_ARG], BRACE_LEFT_HASH: %w[tLBRACE], BRACE_RIGHT: ["'}'"],
      BRACKET_LEFT: ["'['"], BRACKET_LEFT_ARRAY: %w[tLBRACK], BRACKET_LEFT_RIGHT: %w[tAREF],
      BRACKET_LEFT_RIGHT_EQUAL: %w[tASET], BRACKET_RIGHT: ["']'"], CARET: ["'^'"],
      CHARACTER_LITERAL: %w[tCHAR], CLASS_VARIABLE: %w[tCVAR], COLON: ["':'"], COLON_COLON: %w[tCOLON2],
      COMMA: ["','"], CONSTANT: %w[tCONSTANT], DOT: ["'.'"], DOT_DOT: %w[tDOT2], DOT_DOT_DOT: %w[tDOT3],
      EMBEXPR_BEGIN: %w[tSTRING_DBEG], EMBEXPR_END: %w[tSTRING_DEND], EMBVAR: %w[tSTRING_DVAR],
      EQUAL: ["'='"], EQUAL_EQUAL: %w[tEQ], EQUAL_EQUAL_EQUAL: %w[tEQQ], EQUAL_GREATER: %w[tASSOC],
      EQUAL_TILDE: %w[tMATCH], FLOAT: %w[tFLOAT], FLOAT_IMAGINARY: %w[tIMAGINARY], FLOAT_RATIONAL: %w[tRATIONAL],
      FLOAT_RATIONAL_IMAGINARY: %w[tIMAGINARY], GLOBAL_VARIABLE: %w[tGVAR], GREATER: ["'>'"],
      GREATER_EQUAL: %w[tGEQ], GREATER_GREATER: %w[tRSHFT], HEREDOC_END: %w[tSTRING_END],
      IDENTIFIER: %w[tIDENTIFIER], INSTANCE_VARIABLE: %w[tIVAR], INTEGER: %w[tINTEGER],
      INTEGER_IMAGINARY: %w[tIMAGINARY], INTEGER_RATIONAL: %w[tRATIONAL], INTEGER_RATIONAL_IMAGINARY: %w[tIMAGINARY],
      KEYWORD_BEGIN_UPCASE: %w[keyword_BEGIN], KEYWORD_END_UPCASE: %w[keyword_END],
      KEYWORD_DO: %w[keyword_do keyword_do_block keyword_do_cond keyword_do_LAMBDA],
      KEYWORD_DO_BLOCK: %w[keyword_do_block], KEYWORD_DO_LAMBDA: %w[keyword_do_LAMBDA], KEYWORD_DO_LOOP: %w[keyword_do_cond],
      KEYWORD_IF_MODIFIER: %w[modifier_if], KEYWORD_UNLESS_MODIFIER: %w[modifier_unless],
      KEYWORD_WHILE_MODIFIER: %w[modifier_while], KEYWORD_UNTIL_MODIFIER: %w[modifier_until],
      KEYWORD_RESCUE_MODIFIER: %w[modifier_rescue], KEYWORD___ENCODING__: %w[keyword__ENCODING__],
      KEYWORD___FILE__: %w[keyword__FILE__], KEYWORD___LINE__: %w[keyword__LINE__],
      LABEL: %w[tLABEL], LABEL_END: %w[tLABEL_END], LAMBDA_BEGIN: %w[tLAMBEG], LESS: ["'<'"],
      LESS_EQUAL: %w[tLEQ], LESS_EQUAL_GREATER: %w[tCMP], LESS_LESS: %w[tLSHFT], METHOD_NAME: %w[tFID],
      MINUS: ["'-'"], MINUS_GREATER: %w[tLAMBDA], NEWLINE: ["'\\n'"], NEWLINE_TERMINATOR: ["'\\n'"], NUMBERED_REFERENCE: %w[tNTH_REF],
      PARENTHESIS_LEFT: ["'('"], PARENTHESIS_LEFT_PARENTHESES: %w[tLPAREN_ARG], PARENTHESIS_LEFT_GROUPING: %w[tLPAREN],
      PARENTHESIS_RIGHT: ["')'", "tRPAREN"], PERCENT: ["'%'"], PERCENT_LOWER_I: %w[tQSYMBOLS_BEG],
      PERCENT_LOWER_W: %w[tQWORDS_BEG], PERCENT_UPPER_I: %w[tSYMBOLS_BEG], PERCENT_UPPER_W: %w[tWORDS_BEG],
      PERCENT_LOWER_X: %w[tXSTRING_BEG], PLUS: ["'+'"], PIPE: ["'|'"], PIPE_PIPE: %w[tOROP],
      QUESTION_MARK: ["'?'"], REGEXP_BEGIN: %w[tREGEXP_BEG], REGEXP_END: %w[tREGEXP_END], SEMICOLON: ["';'"],
      SLASH: ["'/'"], STAR: ["'*'"], STAR_STAR: %w[tPOW], STRING_BEGIN: %w[tSTRING_BEG],
      STRING_CONTENT: %w[tSTRING_CONTENT], STRING_END: %w[tSTRING_END], SYMBOL_BEGIN: %w[tSYMBEG],
      TILDE: ["'~'"], UAMPERSAND: %w[tAMPER], UCOLON_COLON: %w[tCOLON3],
      UDOT_DOT: %w[tBDOT2 tDOT2], UDOT_DOT_DOT: %w[tBDOT3 tDOT3],
      UMINUS: %w[tUMINUS], UMINUS_NUM: %w[tUMINUS_NUM], UPLUS: %w[tUPLUS], USTAR: %w[tSTAR],
      USTAR_STAR: %w[tDSTAR], XSTRING_BEGIN: %w[tXSTRING_BEG], EOF: %w[END_OF_INPUT]
    })
    SKIP = %i[EMBDOC_BEGIN EMBDOC_LINE EMBDOC_END IGNORED_NEWLINE __END__].freeze
    SEPARATORS = %i[WORDS_SEP WORDS_SEP_IMPLICIT].freeze
    FALLBACKS = %i[UDOT_DOT UDOT_DOT_DOT].freeze
    WORD_LISTS = %i[PERCENT_LOWER_W PERCENT_UPPER_W PERCENT_LOWER_I PERCENT_UPPER_I].freeze
    EXPR_BEG_ANY = 1 | 64 | 512
    EXPR_ARG_LABELED = 16 | 2048
    EXPR_LABEL = 1024
    IGNORED_NEWLINE_STATES = 1 | 128 | 256 | 512
    HIDDEN = %i[MISSING NOT_PROVIDED].freeze
    ASSIGNMENTS = %i[
      AMPERSAND_AMPERSAND_EQUAL AMPERSAND_EQUAL CARET_EQUAL GREATER_GREATER_EQUAL
      LESS_LESS_EQUAL MINUS_EQUAL PERCENT_EQUAL PIPE_EQUAL PIPE_PIPE_EQUAL PLUS_EQUAL
      SLASH_EQUAL STAR_EQUAL STAR_STAR_EQUAL
    ].freeze

    def self.terminals(type)
      return MAP[type] if MAP.key?(type)
      return %w[tOP_ASGN] if ASSIGNMENTS.include?(type)
      return ["keyword_#{type.to_s.delete_prefix("KEYWORD_").downcase}"] if type.start_with?("KEYWORD_")
    end

    def self.handles?(type)
      SKIP.include?(type) || SEPARATORS.include?(type) || HIDDEN.include?(type) ||
        %i[COMMENT HEREDOC_START].include?(type) || terminals(type)
    end

    def initialize(terms)
      @terms = terms
      @mapping = MAP.to_h { |type, names| [type, resolve(type, names)] }
      ASSIGNMENTS.each { |type| @mapping[type] = resolve(type, %w[tOP_ASGN]) }
      @space = resolve(:WORDS_SEP, ["' '"])
    end

    def tokens(lexed)
      return enum_for(__method__, lexed) unless block_given?

      separator = false
      depth = 0
      word_lists = []
      word_start = nil
      previous_state = EXPR_BEG_ANY
      comment = nil
      lexed.each_with_index do |(token, state), index|
        type = token.type
        if type == :COMMENT
          if state && comment.nil? && (state & IGNORED_NEWLINE_STATES).zero? &&
             (state & ~EXPR_LABEL) != EXPR_ARG_LABELED && token.value.end_with?("\n")
            comment = token
          end
          previous_state = state if state
          next
        end
        if SKIP.include?(type)
          previous_state = state if state && type == :IGNORED_NEWLINE
          next
        end

        if comment
          unless type == :DOT || type == :AMPERSAND_DOT
            yield Token.new(@mapping.fetch(:NEWLINE), :NEWLINE, comment.location)
            previous_state = EXPR_BEG_ANY
          end
          comment = nil
        end
        type = legacy_type(type, state, previous_state) if state
        previous_state = type == :EMBEXPR_BEGIN ? EXPR_BEG_ANY : state
        if type == :STRING_END && word_lists.last == depth
          word_lists.pop
          yield Token.new(@space, :WORDS_SEP_IMPLICIT, token.location) unless separator
        end

        space = SEPARATORS.include?(type)
        next if space && separator

        word_list = WORD_LISTS.include?(type)
        if word_list && token.value.b.match?(/\A%.[[:space:]]/)
          raise UnmappedToken.new("SX-E002", token, "Whitespace cannot delimit a legacy Ruby word or symbol list")
        end

        separator = space
        candidates = if space
          @space
        elsif type == :HEREDOC_START
          if token.value.b.match?(/\A<<[-~]["'`][[:space:]]/)
            raise UnmappedToken.new("SX-E002", token, "Legacy Ruby strips leading whitespace before matching an indented heredoc identifier")
          end
          name = token.value.end_with?("`") ? "tXSTRING_BEG" : "tSTRING_BEG"
          resolve(type, [name])
        else
          @mapping.fetch(type) do
            names = self.class.terminals(type)
            unless names
              raise UnmappedToken.new("SX-E900", token, "Unmapped Prism token #{type}")
            end
            @mapping[type] = resolve(type, names)
          end
        end

        if candidates.empty?
          raise UnmappedToken.new("SX-E002", token, "Ruby grammar has no terminal for #{type}")
        end

        location = token.location
        if type == :STRING_CONTENT && word_lists.last == depth
          if lexed[index + 1]&.first&.type == :STRING_CONTENT
            word_start ||= location
            next
          elsif word_start
            location = word_start.join(location)
            word_start = nil
          end
        end

        yield Token.new(candidates, type, location)
        if word_list
          word_lists << depth
          yield Token.new(@space, :WORDS_SEP_IMPLICIT, token.location)
          separator = true
        elsif type == :EMBEXPR_BEGIN
          depth += 1
        elsif type == :EMBEXPR_END
          depth -= 1
        end
      end
    end

    private

    def legacy_type(type, state, previous_state)
      case type
      when :BRACE_LEFT
        return :BRACE_LEFT_HASH if (state & EXPR_LABEL) != 0
      when :PARENTHESIS_LEFT, :PARENTHESIS_LEFT_PARENTHESES
        if (previous_state & EXPR_BEG_ANY) != 0 ||
           (previous_state & EXPR_ARG_LABELED) == EXPR_ARG_LABELED
          return :PARENTHESIS_LEFT_GROUPING
        end
      end
      type
    end

    def resolve(type, names)
      candidates = names.filter_map { |name| @terms[name] }
      FALLBACKS.include?(type) ? candidates.first(1) : candidates
    end
  end
end
