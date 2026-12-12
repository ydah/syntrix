# frozen_string_literal: true

require_relative "errors"
require_relative "lexeme"
require_relative "source"
require_relative "profile"
require_relative "scope"
require_relative "keywords"
require_relative "lex_state"

module Syntrix
  class Lexer
    include LexState::Bits

    IDENTIFIER = /\G[A-Za-z_\x80-\xff][A-Za-z_0-9\x80-\xff]*/n
    DIGITS = /\G[0-9]+/n
    WHITESPACE = [9, 10, 11, 12, 13, 32].freeze
    MAGIC_SEPARATORS = [34, 39, 58, 59].freeze
    CLOSING_DELIMITER_LINES = { 41 => 10321, 93 => 10328, 125 => 10337 }.freeze
    GLOBAL_PUNCTUATION = %q[~*$?!@/\;,.=:<>"].bytes.freeze

    class LexError < Error
      attr_reader :location

      def initialize(message, location)
        super(message)
        @location = location
      end
    end

    attr_reader :source, :scope, :last_token, :profile, :lex_state

    def initialize(source, version:, trace: nil)
      @source = Source.new(source)
      @profile = VersionProfile.new(version)
      @keywords = Keywords::TABLES.fetch(version)
      @trace = trace
      @bytes = @source.bytes
      @offset = @bytes.start_with?("\xef\xbb\xbf".b) ? 3 : 0
      @lex_state = LexState.new(trace: trace)
      @scope = Scope.new(trace: trace)
      @literal = nil
    end

    def initial_location = @source.location(@offset, @offset)

    def next_token
      if @literal
        token = literal_token
      else
        token = parser_yylex
        resume_literal_after_token(token)
      end
      @last_token = token
    end

    private

    def state!(bits, line) = @lex_state.state!(bits, line)
    def change_stack(kind, operation, line, value = nil) = @lex_state.change_stack(kind, operation, line, value)

    def peek(delta = 0) = @bytes.getbyte(@offset + delta)

    def take
      byte = peek
      @offset += 1 if byte
      byte
    end

    def take_if(byte)
      return false unless peek == byte

      @offset += 1
      true
    end

    def emit(symbol, start, value = nil, finish = @offset)
      Lexeme.new(symbol, value, @source.location(start, finish))
    end

    def syntax(message, start = @offset, finish = @offset)
      raise LexError.new(message, @source.location(start, finish))
    end

    def space?(byte) = WHITESPACE.include?(byte)
    def digit?(byte) = byte && byte.between?(48, 57)
    def identifier?(byte) = byte && (byte >= 128 || byte == 95 || byte.between?(65, 90) || byte.between?(97, 122))
    def state?(bits) = (@lex_state.state & bits) != 0
    def labeled_argument? = (@lex_state.state & (EXPR_ARG | EXPR_LABELED)) == (EXPR_ARG | EXPR_LABELED)
    def expression_begin? = state?(EXPR_BEG_ANY) || labeled_argument?
    def argument_prefix?(space) = space && state?(EXPR_ARG_ANY) && !space?(peek)
    def after_operator? = state?(EXPR_FNAME | EXPR_DOT)
    def label_possible?(command) = (state?(EXPR_LABEL | EXPR_ENDFN) && !command) || state?(EXPR_ARG_ANY)
    def lambda_beginning? = @lex_state.lpar_beg == @lex_state.paren_nest

    # parse.y v3_2_11:9827 parser_yylex
    def parser_yylex
      command = @lex_state.command_start
      @lex_state.command_start = false
      space = false
      loop do
        start = @offset
        case byte = take
        when nil
          return heredoc_eof_token || emit("END_OF_INPUT", start)
        when 0, 4, 26
          return emit("END_OF_INPUT", start)
        when 32, 9, 11, 12
          space = true
        when 13
          if take_if(10)
            token = newline(start)
            return token if token
          else
            space = true
          end
        when 10
          token = newline(start)
          return token if token
        when 35
          comment(start)
          take_if(10)
          token = newline(start, from_comment: true)
          return token if token
        when 92
          if take_if(10) || (peek == 13 && peek(1) == 10 && take && take)
            resume_heredoc_line
            space = true
          elsif take_if(32)
            return emit("tSP", start)
          else
            symbol = @profile.on?(:grammar_has_backslash_token) ? "'\\\\'" : "YYUNDEF"
            return emit(symbol, start)
          end
        when 48..57
          @offset -= 1
          return parse_numeric(start)
        when 61
          if line_start?(start) && @bytes.match?(/\Gbegin(?=\s|\z)/n, @offset)
            embedded_document(start)
          else
            return equals(start)
          end
        when 95
          if line_start?(start) && @bytes.match?(/\G_END__(?=\r?\n|\z)/n, @offset)
            @offset = @bytes.bytesize
            return emit("END_OF_INPUT", start, nil, start + 1)
          end
          return parse_ident(start, command)
        when 34, 39
          return start_quoted(start, byte, label: label_possible?(command))
        when 96
          if state?(EXPR_FNAME)
            state!(EXPR_ENDFN, 10131)
            return emit("'`'", start, "`")
          elsif state?(EXPR_DOT)
            state!(command ? EXPR_CMDARG : EXPR_ARG, command ? 10136 : 10138)
            return emit("'`'", start, "`")
          end
          return start_quoted(start, byte)
        when 36
          return parse_gvar(start)
        when 64
          return parse_atmark(start)
        when 40, 41, 91, 93, 123, 125
          return delimiter(byte, start, space)
        else
          return punctuation(byte, start, space) unless identifier?(byte)

          return parse_ident(start, command)
        end
      end
    end

    # parse.y v3_2_11:9692 parse_ident
    def parse_ident(start, command)
      spelling = IDENTIFIER.match(@bytes, start)[0]
      @offset = start + spelling.bytesize
      kind = nil
      if [33, 63].include?(peek) && peek(1) != 61
        spelling += take.chr
        kind = "tFID"
      elsif peek == 61 && state?(EXPR_FNAME) &&
            ![126, 62].include?(peek(1)) && (peek(1) != 61 || peek(2) == 62)
        spelling += take.chr
        kind = "tIDENTIFIER"
      end

      name = spelling.dup.force_encoding(@source.encoding)
      syntax("invalid multibyte char (#{@source.encoding.name})", start, @offset) unless name.valid_encoding?
      if label_possible?(command) && peek == 58 && peek(1) != 58
        take
        state!(EXPR_ARG | EXPR_LABELED, 9729)
        return emit("tLABEL", start, name)
      end

      previous = @lex_state.state
      if !state?(EXPR_DOT) && (keyword = @keywords[spelling])
        return reserved_word(keyword, previous, start, spelling)
      end

      if state?(EXPR_BEG_ANY | EXPR_ARG_ANY | EXPR_DOT)
        state!(command ? EXPR_CMDARG : EXPR_ARG, command ? 9793 : 9796)
      elsif @lex_state.state == EXPR_FNAME
        state!(EXPR_ENDFN, 9800)
      else
        state!(EXPR_END, 9803)
      end

      unless kind
        first_byte = name.getbyte(0)
        constant = first_byte.between?(65, 90) || (first_byte >= 128 && name.match?(/\A[[:upper:]]/))
        kind = constant ? "tCONSTANT" : "tIDENTIFIER"
      end
      numbered = @profile.numbered_parameter?(name) && @profile.on?(:lexer_treats_numbered_names_as_variables)
      if ((previous & (EXPR_DOT | EXPR_FNAME)).zero?) && kind == "tIDENTIFIER" && (@scope.defined?(name) || numbered)
        state!(EXPR_END | EXPR_LABEL, 9811)
      end
      emit(kind, start, name)
    end

    def reserved_word(keyword, previous, start, spelling)
      symbol, modifier, next_state = keyword
      if state?(EXPR_FNAME)
        state!(EXPR_ENDFN, 9763)
        return emit(symbol, start, spelling)
      end

      state!(next_state, 9767)
      @lex_state.command_start = true if state?(EXPR_BEG)
      if symbol == "keyword_do"
        symbol = if lambda_beginning?
          @lex_state.lpar_beg = -1
          "keyword_do_LAMBDA"
        elsif @lex_state.bitstack(:cond)[0] == 1
          "keyword_do_cond"
        elsif @lex_state.bitstack(:cmdarg)[0] == 1 && (previous & EXPR_CMDARG).zero?
          "keyword_do_block"
        else
          symbol
        end
      elsif modifier != symbol
        primary = EXPR_BEG | EXPR_LABELED
        primary |= EXPR_CLASS if @profile.on?(:lexer_class_uses_primary_keywords)
        if (previous & primary).zero?
          state!(EXPR_BEG | EXPR_LABEL, 9785)
          symbol = modifier
        end
      end
      emit(symbol, start, spelling)
    end

    def newline(start, from_comment: false)
      previous_end = @offset
      resume_heredoc_line
      ignored = state?(EXPR_BEG | EXPR_CLASS | EXPR_FNAME | EXPR_DOT) && !state?(EXPR_LABELED)
      return if ignored || (labeled_argument? && !@lex_state.in_kwarg)

      unless labeled_argument?
        preserve_span = @profile.on?(:lexer_preserves_newline_span)
        loop do
          following = @offset
          following += 1 while [9, 11, 12, 13, 32].include?(@bytes.getbyte(following))
          char = @bytes.getbyte(following)
          neighbor = @bytes.getbyte(following + 1)
          return if (char == 46 && neighbor != 46) || (char == 38 && neighbor == 46)
          return if @profile.on?(:lexer_continues_before_leading_logical) && leading_logical?(following)
          break unless char == 35 && @profile.on?(:lexer_skips_comment_before_leading_dot)

          @offset = following + 1
          comment(following)
          take_if(10)
          if from_comment || !preserve_span
            start = following
            previous_end = @offset
          end
          resume_heredoc_line
        end
        unless preserve_span
          start = previous_end - 1
          start -= 1 if start.positive? && @bytes.getbyte(start) == 10 && @bytes.getbyte(start - 1) == 13
          previous_end = start
        end
      end

      @lex_state.command_start = true
      state!(EXPR_BEG, 9960)
      emit("'\\n'", start, nil, previous_end)
    end

    # parse.y v4_0_10:10620 continues a line before `&&`, `||`, `and`, or `or`
    def leading_logical?(at)
      case @bytes.getbyte(at)
      when 38, 124
        @bytes.getbyte(at + 1) == @bytes.getbyte(at) && @bytes.getbyte(at + 2) != 61
      when 97, 111
        word = @bytes.getbyte(at) == 97 ? "and" : "or"
        following = @bytes.getbyte(at + word.bytesize)
        @bytes.byteslice(at, word.bytesize) == word && !identifier?(following) && !digit?(following) &&
          following != 33 && following != 63
      end
    end

    def comment(start)
      finish = @bytes.index("\n", @offset) || @bytes.bytesize
      if comment_at_top?(start)
        text = @bytes.byteslice(start + 1..finish)
        name = file_encoding_name(text) unless magic_comment(text, start, finish)
        set_source_encoding(name, start, finish) if name
      end
      @offset = finish
    end

    # parse.y v4_0_10:9361 comment_at_top
    def comment_at_top?(start)
      line_begin = (@bytes.rindex("\n", start - 1) || -1) + 1 if start.positive?
      @source.line(start) == (@bytes.start_with?("#!") ? 2 : 1) &&
        (!line_begin || @bytes.byteslice(line_begin...start).match?(/\A[ \t\f\v\r]*\z/n))
    end

    # parse.y v4_0_10:9541 parser_magic_comment reads `name: value` pairs,
    # inside `-*-` markers or as the whole comment, and reports whether the
    # comment had that form. Only a comment at the top can set the encoding,
    # so Syntrix reads magic comments there alone.
    def magic_comment(text, start, finish)
      return false if text.bytesize <= 7

      position = 0
      limit = text.bytesize
      indicator = false
      if (marker = text.index("-*-"))
        limit = text.index("-*-", marker + 3) or return false
        position = marker + 3
        indicator = true
      end
      while position < limit
        position += 1 while position < limit && (MAGIC_SEPARATORS.include?(text.getbyte(position)) || space?(text.getbyte(position)))
        name_start = position
        position += 1 while position < limit && !MAGIC_SEPARATORS.include?(text.getbyte(position)) && !space?(text.getbyte(position))
        name_end = position
        position += 1 while position < limit && space?(text.getbyte(position))
        break if position >= limit
        unless text.getbyte(position) == 58
          return false unless indicator

          next
        end

        position += 1
        position += 1 while position < limit && space?(text.getbyte(position))
        break if position >= limit

        if text.getbyte(position) == 34
          value_start = position += 1
          while position < limit && text.getbyte(position) != 34
            position += 1 if text.getbyte(position) == 92
            position += 1
          end
          value_end = position
          position += 1 if position < limit
        else
          value_start = position
          position += 1 while position < limit && ![34, 59].include?(text.getbyte(position)) && !space?(text.getbyte(position))
          value_end = position
        end
        if indicator
          position += 1 while position < limit && (text.getbyte(position) == 59 || space?(text.getbyte(position)))
        else
          position += 1 while position < limit && space?(text.getbyte(position))
          return false if position < limit
        end

        name = text.byteslice(name_start...name_end).tr("-", "_")
        if %w[coding encoding].any? { |key| key.casecmp?(name) }
          set_source_encoding(text.byteslice(value_start...value_end), start, finish)
        end
      end
      true
    end

    # parse.y v4_0_10:9634 set_file_encoding finds `coding` followed by `:` or
    # `=` anywhere in a comment that is not a magic comment.
    def file_encoding_name(text)
      position = 0
      separator = false
      loop do
        return if text.bytesize - position <= 6

        case text.getbyte(position + 6)
        when 67, 99 then position += 6
        when 79, 111 then position += 5
        when 68, 100 then position += 4
        when 73, 105 then position += 3
        when 78, 110 then position += 2
        when 71, 103 then position += 1
        else
          separator = [58, 61].include?(text.getbyte(position + 6))
          position += 6
          if separator || space?(text.getbyte(position))
            break if text.byteslice(position - 6, 6).casecmp?("coding")

            separator = false
          end
        end
      end
      loop do
        loop do
          position += 1
          return if position >= text.bytesize
          break unless space?(text.getbyte(position))
        end
        break if separator
        return unless [58, 61].include?(text.getbyte(position))

        separator = true
        position += 1
      end
      text.byteslice(position..)[/\A[-\w]*/n]
    end

    def set_source_encoding(value, start, finish)
      name = value.sub(/-(?:unix|dos|mac)\z/i, "")
      begin
        encoding = Encoding.find(name)
      rescue ArgumentError
        syntax("unknown encoding name: #{name}", start, finish)
      end
      syntax("#{encoding.name} is not ASCII compatible", start, finish) unless encoding.ascii_compatible?
      @source.encoding = encoding
    end

    def line_start?(offset) = offset.zero? || @bytes.getbyte(offset - 1) == 10

    def embedded_document(start)
      while (line_end = @bytes.index("\n", @offset))
        @offset = line_end + 1
        if @bytes.match?(/\G=end(?=\s|\z)/n, @offset)
          finish = @bytes.index("\n", @offset)
          @offset = finish ? finish + 1 : @bytes.bytesize
          return
        end
      end
      syntax("embedded document meets end of file", start, @bytes.bytesize)
    end

    def equals(start)
      state!(after_operator? ? EXPR_ARG : EXPR_BEG, 10053)
      symbol = if take_if(61)
        take_if(61) ? "tEQQ" : "tEQ"
      elsif take_if(126)
        "tMATCH"
      elsif take_if(62)
        "tASSOC"
      else
        "'='"
      end
      emit(symbol, start)
    end

    def delimiter(byte, start, space)
      case byte
      when 40 then emit(open_paren(space), start)
      when 91 then open_bracket(start, space)
      when 123 then emit(open_brace, start)
      else close_delimiter(byte, start)
      end
    end

    def open_paren(space)
      result = if expression_begin?
        "tLPAREN"
      elsif space && (state?(EXPR_ARG_ANY) || (@lex_state.state & (EXPR_END | EXPR_LABEL)) == (EXPR_END | EXPR_LABEL))
        "tLPAREN_ARG"
      else
        "'('"
      end
      @lex_state.paren_nest += 1
      change_stack(:cond, :push, 10439, 0)
      change_stack(:cmdarg, :push, 10440, 0)
      state!(EXPR_BEG | EXPR_LABEL, 10441)
      result
    end

    def open_bracket(start, space)
      @lex_state.paren_nest += 1
      if after_operator?
        if take_if(93)
          @lex_state.paren_nest -= 1
          state!(EXPR_ARG, 10449)
          return emit(take_if(61) ? "tASET" : "tAREF", start)
        end
        state!(EXPR_ARG | EXPR_LABEL, 10457)
        return emit("'['", start)
      end
      result = expression_begin? || (state?(EXPR_ARG_ANY) && (space || state?(EXPR_LABELED)))
      state!(EXPR_BEG | EXPR_LABEL, 10466)
      change_stack(:cond, :push, 10467, 0)
      change_stack(:cmdarg, :push, 10468, 0)
      emit(result ? "tLBRACK" : "'['", start)
    end

    def open_brace
      @lex_state.brace_nest += 1
      open_interpolation_brace
      result = if lambda_beginning?
        "tLAMBEG"
      elsif state?(EXPR_LABELED)
        "tLBRACE"
      elsif state?(EXPR_ARG_ANY | EXPR_END | EXPR_ENDFN)
        "'{'"
      elsif state?(EXPR_ENDARG)
        "tLBRACE_ARG"
      else
        "tLBRACE"
      end
      if result == "tLBRACE"
        state!(EXPR_BEG | EXPR_LABEL, 10488)
      else
        @lex_state.command_start = true
        state!(EXPR_BEG, 10485)
      end
      @lex_state.paren_nest += 1
      change_stack(:cond, :push, 10491, 0)
      change_stack(:cmdarg, :push, 10492, 0)
      result
    end

    def close_delimiter(byte, start)
      operation = @profile.on?(:parser_uses_nested_command_stack) ? :pop : :lexpop
      unmatched_brace = false
      if byte == 125
        if (token = close_interpolation_brace(start))
          return token
        end
        unmatched_brace = @lex_state.brace_nest.zero?
        @lex_state.brace_nest -= 1
        return emit("tSTRING_DEND", start) if unmatched_brace && operation == :pop
      end
      line = CLOSING_DELIMITER_LINES.fetch(byte)
      change_stack(:cond, operation, line)
      change_stack(:cmdarg, operation, line + 1)
      state!(byte == 41 ? EXPR_ENDFN : EXPR_END, line + 2)
      return emit("tSTRING_DEND", start) if unmatched_brace

      @lex_state.paren_nest -= 1
      emit("'#{byte.chr}'", start)
    end

    def punctuation(byte, start, space)
      case byte
      when 42, 38, 124 then prefix_operator(byte, start, space)
      when 43, 45 then sign(byte, start, space)
      when 46 then dot(start)
      when 58 then colon(start, space)
      when 60, 62 then comparison(byte, start, space)
      when 37
        return start_percent(start) if expression_begin? || (peek != 61 && argument_prefix?(space)) || (peek == 115 && state?(EXPR_FITEM))
        assignable_operator("%", start, peek == 61 ? 9454 : 9460)
      when 47
        return start_regexp(start) if expression_begin? || (peek != 61 && argument_prefix?(space))
        assignable_operator("/", start, peek == 61 ? 10381 : 10390)
      when 63 then parse_qmark(start)
      when 33 then bang(start)
      when 94 then assignable_operator("^", start, peek == 61 ? 10396 : 10399)
      when 126
        unary_method = after_operator?
        take_if(64) if unary_method
        state!(unary_method ? EXPR_ARG : EXPR_BEG, unary_method ? 10417 : 10420)
        emit("'~'", start, "~")
      when 59
        @lex_state.command_start = true
        state!(EXPR_BEG, 10404)
        emit("';'", start)
      when 44
        state!(EXPR_BEG | EXPR_LABEL, 10409)
        emit("','", start)
      else
        syntax("Invalid char #{quote(format("\\x%02X", byte))} in expression", start, @offset)
      end
    end

    def assignable_operator(operator, start, line)
      if take_if(61)
        state!(EXPR_BEG, line)
        emit("tOP_ASGN", start, operator)
      else
        state!(after_operator? ? EXPR_ARG : EXPR_BEG, line)
        emit("'#{operator}'", start, operator)
      end
    end

    def prefix_operator(byte, start, space)
      if byte == 38 && take_if(46)
        state!(EXPR_DOT, 10171)
        return emit("tANDDOT", start, "&.")
      end

      operator = byte.chr
      doubled = take_if(byte)
      operator *= 2 if doubled
      if doubled && byte != 42
        split_pipe = byte == 124 && state?(EXPR_BEG)
        state!(EXPR_BEG, byte == 38 ? 10155 : 10195)
        return assignable_operator(operator, start, byte == 38 ? 10158 : 10198) if peek == 61
        if split_pipe
          @offset -= 1
          return emit("'|'", start, "|")
        end

        return emit(byte == 38 ? "tANDOP" : "tOROP", start, operator)
      end
      if peek == 61
        line = { 42 => (doubled ? 9967 : 9985), 38 => 10166, 124 => 10211 }.fetch(byte)
        return assignable_operator(operator, start, line)
      end

      prefix = expression_begin? || argument_prefix?(space)
      symbol, line = case byte
      when 42 then [doubled ? (prefix ? "tDSTAR" : "tPOW") : (prefix ? "tSTAR" : "'*'"), 10000]
      when 38 then [prefix ? "tAMPER" : "'&'", 10190]
      when 124 then ["'|'", 10214]
      end
      bits = after_operator? ? EXPR_ARG : (byte == 124 && !doubled ? EXPR_BEG | EXPR_LABEL : EXPR_BEG)
      state!(bits, line)
      emit(symbol, start, operator)
    end

    def sign(byte, start, space)
      operator = byte.chr
      unary = byte == 43 ? "tUPLUS" : "tUMINUS"
      if after_operator?
        state!(EXPR_ARG, byte == 43 ? 10221 : 10248)
        return emit(take_if(64) ? unary : "'#{operator}'", start, operator)
      end
      return assignable_operator(operator, start, byte == 43 ? 10230 : 10257) if peek == 61
      if byte == 45 && take_if(62)
        state!(EXPR_ENDFN, 10261)
        return emit("tLAMBDA", start)
      end
      if expression_begin? || argument_prefix?(space)
        state!(EXPR_BEG, byte == 43 ? 10234 : 10265)
        if digit?(peek)
          return parse_numeric(start) if byte == 43
          return emit("tUMINUS_NUM", start)
        end
        return emit(unary, start, operator)
      end

      state!(EXPR_BEG, byte == 43 ? 10241 : 10272)
      emit("'#{operator}'", start, operator)
    end

    def bang(start)
      if after_operator?
        state!(EXPR_ARG, 10006)
        return emit("'!'", start, "!") if take_if(64)
      else
        state!(EXPR_BEG, 10012)
      end
      symbol = take_if(61) ? "tNEQ" : (take_if(126) ? "tNMATCH" : "'!'")
      emit(symbol, start)
    end

    def dot(start)
      begins = expression_begin?
      last = @lex_state.state
      state!(EXPR_BEG, 10278)
      unless take_if(46)
        if digit?(peek)
          message = "no .<digit> floating literal anymore; put 0 before dot"
          if @profile.on?(:lexer_leaves_fraction_to_dot)
            parse_numeric(start, leading_dot: true)
            if start.positive? && digit?(@bytes.getbyte(start - 1))
              message = "unexpected fraction part after numeric literal"
            end
          end
          syntax(message, start, @offset)
        end
        state!(EXPR_DOT, 10312)
        return emit("'.'", start)
      end

      if take_if(46)
        if @lex_state.in_argdef && @profile.on?(:argdef_dots_are_tbdot3)
          state!(EXPR_ENDARG, 10282)
          return emit("tBDOT3", start)
        end
        dropped_label = !@profile.on?(:parser_rejects_forwarding_in_lambda_parameters) && @lex_state.lpar_beg >= 0 &&
          @lex_state.lpar_beg + 1 == @lex_state.paren_nest && (last & EXPR_LABEL) != 0
        emit(begins && !dropped_label && @profile.on?(:lexer_has_beginless_ranges) ? "tBDOT3" : "tDOT3", start)
      else
        emit(begins && @profile.on?(:lexer_has_beginless_ranges) ? "tBDOT2" : "tDOT2", start)
      end
    end

    def colon(start, space)
      if take_if(58)
        if expression_begin? || (space && state?(EXPR_ARG_ANY))
          state!(EXPR_BEG, 10347)
          return emit("tCOLON3", start, "::")
        end
        state!(EXPR_DOT, 10351)
        return emit("tCOLON2", start, "::")
      end
      if state?(EXPR_END_ANY) || space?(peek) || peek == 35
        state!(EXPR_BEG, 10357)
        return emit("':'", start)
      end
      return start_symbol(start, take) if [34, 39].include?(peek)

      state!(EXPR_FNAME, 10371)
      emit("tSYMBEG", start)
    end

    def comparison(byte, start, space)
      operator = byte.chr
      doubled = take_if(byte)
      if byte == 60 && doubled && !state?(EXPR_DOT | EXPR_CLASS | EXPR_END_ANY) &&
         (!state?(EXPR_ARG_ANY) || state?(EXPR_LABELED) || space)
        token = start_heredoc(start)
        return token if token
      end

      method_name = after_operator?
      @lex_state.command_start = true if byte == 60 && state?(EXPR_CLASS)
      line = byte == 60 ? (method_name ? 10080 : 10085) : 10107
      state!(method_name ? EXPR_ARG : EXPR_BEG, line)
      if doubled
        operator *= 2
        return assignable_operator(operator, start, byte == 60 ? 10097 : 10114) if peek == 61

        return emit(byte == 60 ? "tLSHFT" : "tRSHFT", start, operator)
      end
      if take_if(61)
        symbol = byte == 60 ? (take_if(62) ? "tCMP" : "tLEQ") : "tGEQ"
        return emit(symbol, start)
      end
      emit("'#{operator}'", start)
    end

    def parse_qmark(start)
      if state?(EXPR_END_ANY) || space?(peek) || ((identifier?(peek) || digit?(peek)) && (identifier?(peek(1)) || digit?(peek(1))) && peek < 128)
        state!(EXPR_VALUE, state?(EXPR_END_ANY) ? 9301 : 9318)
        return emit("'?'", start)
      end
      syntax("incomplete character syntax", start, @offset) unless peek

      value = read_character(start)
      state!(EXPR_END, 9362)
      emit("tCHAR", start, value)
    end

    def parse_atmark(start)
      symbol = take_if(64) ? "tCVAR" : "tIVAR"
      kind = symbol == "tCVAR" ? "a class" : "an instance"
      match = IDENTIFIER.match(@bytes, @offset)
      unless match
        prefix = @bytes.byteslice(start...@offset)
        message = digit?(peek) ? "#{quote("#{prefix}#{peek.chr}")} is not allowed as #{kind} variable name" :
          "#{quote(prefix)} without identifiers is not allowed as #{kind} variable name"
        syntax(message, start, @offset)
      end
      @offset = match.end(0)
      state!(state?(EXPR_FNAME) ? EXPR_ENDFN : EXPR_END, 9656)
      emit(symbol, start, variable_name(start))
    end

    def quote(text)
      @profile.on?(:lexer_uses_single_quotes_in_errors) ? "'#{text}'" : "`#{text}'"
    end

    def variable_name(start)
      name = @bytes.byteslice(start...@offset).force_encoding(@source.encoding)
      syntax("invalid multibyte char (#{@source.encoding.name})", start, @offset) unless name.valid_encoding?
      name
    end

    def parse_gvar(start)
      previous = @lex_state.state
      state!(EXPR_END, 9513)
      symbol = "tGVAR"
      if take_if(48)
        take while identifier?(peek) || digit?(peek)
        state!(EXPR_END, 9611)
        if @offset > start + 2 && @profile.on?(:lexer_rejects_invalid_global_names)
          syntax("#{quote(variable_name(start))} is not allowed as a global variable name", start, @offset)
        end
      elsif digit?(peek)
        symbol = "tNTH_REF" if (previous & EXPR_FNAME).zero?
        @offset = DIGITS.match(@bytes, @offset).end(0)
      elsif [38, 96, 39, 43].include?(peek)
        symbol = "tBACK_REF" if (previous & EXPR_FNAME).zero?
        take
      elsif take_if(45)
        if identifier?(peek) || digit?(peek)
          take
        else
          @offset -= 1
          return emit("YYUNDEF", start)
        end
      elsif GLOBAL_PUNCTUATION.include?(peek)
        take
      elsif peek == 95 && !identifier?(peek(1)) && !digit?(peek(1))
        take
      elsif (match = IDENTIFIER.match(@bytes, @offset))
        @offset = match.end(0)
        state!(EXPR_END, 9611)
      else
        if peek && !space?(peek)
          syntax("#{quote("$#{peek.chr}")} is not allowed as a global variable name", start, @offset)
        end
        syntax("#{quote("$")} without identifiers is not allowed as a global variable name", start, @offset)
      end
      emit(symbol, start, variable_name(start))
    end
  end
end

require_relative "lexer/numbers"
require_relative "lexer/literals"
