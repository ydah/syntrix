# frozen_string_literal: true

require_relative "../source"
require_relative "legacy"

module Syntrix
  class Lexer
    Literal = Struct.new(:opener, :closer, :expand, :regexp, :words, :label, :nest, :first, :finished, :heredoc,
      keyword_init: true)
    Heredoc = Struct.new(:name, :mode, :start, :opener_end, :body_start, :indent, :continuation, keyword_init: true)
    class HeredocEOFLocation < Source::Location
      def trace_range
        position = source.trace_position(start_offset, ending: true)
        "#{position}-#{position}"
      end
    end

    PAIRED_DELIMITERS = { 40 => 41, 91 => 93, 123 => 125, 60 => 62 }.freeze
    SIMPLE_ESCAPES = {
      97 => 7, 98 => 8, 101 => 27, 102 => 12, 110 => 10,
      114 => 13, 115 => 32, 116 => 9, 118 => 11
    }.freeze
    REGEXP_FLAGS = { 105 => Regexp::IGNORECASE, 109 => Regexp::MULTILINE, 120 => Regexp::EXTENDED, 111 => 1 << 16 }.freeze
    REGEXP_ESCAPED_TERMS = "$*+.?^|)]}>"
    INTERPOLATED_GLOBALS = %q[~*$?!@/\;,.=:<>"&`'+]
    HEREDOC_IDENTIFIER = /\G[\w\x80-\xFF]+/n

    private

    def start_quoted(start, delimiter, label: false)
      symbol = delimiter == 96 ? "tXSTRING_BEG" : "tSTRING_BEG"
      begin_literal(start, delimiter, symbol, expand: delimiter != 39, label: label)
    end

    def start_symbol(start, delimiter)
      state!(EXPR_FNAME, 10371)
      begin_literal(start, delimiter, "tSYMBEG", expand: delimiter == 34)
    end

    def start_regexp(start)
      begin_literal(start, 47, "tREGEXP_BEG", expand: true, regexp: true)
    end

    def start_percent(start)
      kind = take
      return syntax("unterminated quoted string meets end of file", start) unless kind

      delimiter = kind
      if literal_alnum?(kind)
        delimiter = take
        return syntax("unterminated quoted string meets end of file", start) unless delimiter
      else
        kind = 81
      end
      if delimiter >= 128 || literal_alnum?(delimiter)
        return syntax("unknown type of %string", start)
      end

      closer = PAIRED_DELIMITERS.fetch(delimiter, delimiter)
      case kind
      when 81, 113
        begin_literal(start, closer, "tSTRING_BEG", opener: delimiter, expand: kind == 81)
      when 87, 119
        begin_literal(start, closer, kind == 87 ? "tWORDS_BEG" : "tQWORDS_BEG", opener: delimiter,
          expand: kind == 87, words: true)
      when 73, 105
        begin_literal(start, closer, kind == 73 ? "tSYMBOLS_BEG" : "tQSYMBOLS_BEG", opener: delimiter,
          expand: kind == 73, words: true)
      when 120
        begin_literal(start, closer, "tXSTRING_BEG", opener: delimiter, expand: true)
      when 114
        begin_literal(start, closer, "tREGEXP_BEG", opener: delimiter, expand: true, regexp: true)
      when 115
        state!(EXPR_FNAME | EXPR_FITEM, 9444)
        begin_literal(start, closer, "tSYMBEG", opener: delimiter, expand: false)
      else
        syntax("unknown type of %string", start)
      end
    end

    def read_character(start)
      encoding = @source.encoding
      if peek == 92
        take
        if peek.nil? && @profile.on?(:lexer_reads_backslash_at_eof_as_newline_character)
          value = +"\n"
        elsif peek == 117
          take
          value = literal_unicode_escape(start, single: true)
          encoding = Encoding::UTF_8
        elsif peek && peek >= 128
          value = take_literal_character
        else
          value = read_literal_escape(start).chr(Encoding::BINARY)
        end
      else
        value = take_literal_character
      end
      encoding = Encoding::BINARY if encoding == Encoding::US_ASCII && !value.ascii_only?
      value.force_encoding(encoding)
    end

    def begin_literal(start, closer, symbol, opener: nil, expand:, regexp: false, words: false, label: false)
      @literal = Literal.new(opener: opener == closer ? nil : opener, closer: closer,
        expand: expand, regexp: regexp, words: words, label: label, nest: 0, first: words)
      emit(symbol, start)
    end

    def literal_token
      literal = @literal
      return heredoc_token(literal) if literal.heredoc

      start = @offset
      if literal.words && !literal.finished
        whitespace = literal_space?(peek)
        take_literal_character while literal_space?(peek)
        close = literal.nest.zero? && peek == literal.closer
        if literal.first || whitespace || close
          literal.first = false
          literal.finished = close
          return word_separator(start)
        end
      end
      return finish_literal(literal, start) if literal.nest.zero? && peek == literal.closer

      if peek.nil?
        kind = literal.words ? "list" : literal.regexp ? "regexp" : "string"
        return syntax("unterminated #{kind} meets end of file", start)
      end
      interpolation = literal.expand && interpolation_token(literal)
      return interpolation if interpolation

      content = scan_literal_content(literal)
      if peek.nil?
        kind = literal.words ? "list" : literal.regexp ? "regexp" : "string"
        return syntax("unterminated #{kind} meets end of file", start)
      end
      emit("tSTRING_CONTENT", start, content)
    end

    def word_separator(start)
      return emit("' '", start) if @offset > start || !@last_token

      previous = @last_token.location
      emit("' '", previous.start_offset, nil, previous.end_offset)
    end

    def finish_literal(literal, start)
      take_literal_character
      @literal = nil
      if literal.regexp
        options = regexp_options
        state!(EXPR_END, 7957)
        emit("tREGEXP_END", start, options)
      elsif literal.label && peek == 58 && peek(1) != 58
        take
        if @profile.on?(:lexer_quoted_labels_use_labeled_state)
          state!(EXPR_ARG | EXPR_LABELED, 7962)
        else
          state!(EXPR_BEG | EXPR_LABEL, 7962)
        end
        emit("tLABEL_END", start)
      else
        state!(EXPR_END, literal.words ? 7982 : 7965)
        emit("tSTRING_END", start)
      end
    end

    def regexp_options
      start = @offset
      options = encoding = encoding_flag = 0
      unknown = +""
      while literal_alpha?(peek)
        byte = take
        case byte
        when 110
          encoding_flag = Regexp::NOENCODING
        when 101, 115, 117
          encoding = byte
          encoding_flag = Regexp::FIXEDENCODING
        else
          flag = REGEXP_FLAGS[byte]
          if flag
            options |= flag
          else
            unknown << byte
          end
        end
      end
      unless unknown.empty?
        plural = "s" if unknown.length > 1
        syntax("unknown regexp option#{plural} - #{unknown}", start)
      end
      options | encoding_flag | (encoding << 8)
    end

    def interpolation_token(literal)
      return unless peek == 35

      start = @offset
      case peek(1)
      when 123
        @offset += 2
        (@literal_interpolations ||= []) << [literal, 0]
        @literal = nil
        @lex_state.command_start = true
        emit("tSTRING_DBEG", start)
      when 36, 64
        return unless interpolated_variable?

        take
        @literal_variable = literal
        @literal = nil
        emit("tSTRING_DVAR", start)
      end
    end

    def interpolated_variable?
      initial = peek(2)
      if peek(1) == 36
        return identifier?(peek(3)) if initial == 45
        return digit?(initial) || INTERPOLATED_GLOBALS.include?(initial.chr) if initial && initial < 128 && !identifier?(initial)
      elsif initial == 64
        initial = peek(3)
      end
      identifier?(initial)
    end

    def open_interpolation_brace
      frame = @literal_interpolations&.last
      frame[1] += 1 if frame
    end

    def close_interpolation_brace(start)
      frame = @literal_interpolations&.last
      return unless frame

      if frame[1].positive?
        frame[1] -= 1
        return
      end

      @literal = @literal_interpolations.pop.first
      emit("tSTRING_DEND", start)
    end

    def resume_literal_after_token(token)
      if @literal_variable
        @literal = @literal_variable
        @literal_variable = nil
      end
      token
    end

    def start_heredoc(start)
      identifier_start = @offset
      mode = take if peek == 45 || peek == 126
      quote = peek
      if [39, 34, 96].include?(quote)
        take
        delimiter_start = @offset
        take_literal_character while peek && ![quote, 10, 13].include?(peek)
        return syntax("unterminated here document identifier", start) unless peek == quote

        name = @bytes.byteslice(delimiter_start, @offset - delimiter_start)
        take
      else
        name = HEREDOC_IDENTIFIER.match(@bytes, @offset)&.[](0)
        unless name
          @offset = identifier_start
          return
        end

        @offset += name.bytesize
      end
      body_start = next_physical_line
      heredoc = Heredoc.new(name: name, mode: mode, start: start, opener_end: @offset, body_start: body_start,
        indent: mode == 126 ? Float::INFINITY : 0, continuation: false)
      @literal = Literal.new(expand: quote != 39, nest: 0, heredoc: heredoc)
      @offset = (@heredoc_lines ||= {}).fetch(body_start, body_start)
      emit(quote == 96 ? "tXSTRING_BEG" : "tSTRING_BEG", start, nil, heredoc.opener_end)
    end

    def resume_heredoc_line
      end_of_line = @offset
      finish = @heredoc_lines&.delete(end_of_line)
      return unless finish

      @offset = finish
      @heredoc_eof = end_of_line if finish == @bytes.bytesize
    end

    def heredoc_eof_token
      return unless @heredoc_eof

      location = HeredocEOFLocation.new(@source, @heredoc_eof, @heredoc_eof, false)
      Lexeme.new("END_OF_INPUT", nil, location)
    end

    def heredoc_token(literal)
      heredoc = literal.heredoc
      return complete_heredoc(literal) if literal.finished || heredoc_terminator(heredoc)
      return missing_heredoc(heredoc) if peek.nil?

      note_heredoc_indent(heredoc) if heredoc.indent.positive? && physical_line_start?
      start = @offset
      interpolation = literal.expand && interpolation_token(literal)
      return interpolation if interpolation

      content = scan_literal_content(literal)
      return missing_heredoc(heredoc) if !heredoc.indent.positive? && peek.nil?

      if !heredoc.indent.positive? && heredoc_terminator(heredoc)
        @heredoc_lines[heredoc.body_start] = next_physical_line
        @offset = heredoc.opener_end
        literal.finished = true
        return emit("tSTRING_CONTENT", heredoc.start, content, heredoc.opener_end)
      end
      emit("tSTRING_CONTENT", start, content)
    end

    def missing_heredoc(heredoc)
      name = heredoc.name.dup.force_encoding(@source.encoding)
      syntax(%(can't find string "#{name}" anywhere before EOF), heredoc.start, heredoc.opener_end)
    end

    def complete_heredoc(literal)
      heredoc = literal.heredoc
      @heredoc_lines[heredoc.body_start] = next_physical_line unless literal.finished
      @offset = heredoc.opener_end
      @literal = nil
      state!(EXPR_END, literal.finished ? 7982 : 8454)
      emit("tSTRING_END", heredoc.start, nil, heredoc.opener_end)
    end

    def physical_line_start? = @offset.zero? || @bytes.getbyte(@offset - 1) == 10

    def next_physical_line
      newline = @bytes.index("\n", @offset)
      newline ? newline + 1 : @bytes.bytesize
    end

    def heredoc_terminator(heredoc)
      return false unless physical_line_start? && !heredoc.continuation && peek

      line = @bytes.byteslice(@offset, next_physical_line - @offset).sub(/\r?\n\z/, "")
      line = line.sub(/\A[ \t\v\f\r]*/, "") if heredoc.mode
      line == heredoc.name
    end

    def note_heredoc_indent(heredoc)
      return if heredoc.continuation

      indentation = 0
      index = @offset
      loop do
        case @bytes.getbyte(index)
        when 32 then indentation += 1
        when 9 then indentation = (indentation / 8 + 1) * 8
        when 10, nil then return
        when 13
          return if @bytes.getbyte(index + 1) == 10
          break
        else break
        end
        index += 1
      end
      heredoc.indent = indentation if indentation < heredoc.indent
    end

    def scan_literal_content(literal)
      start = @offset
      result = +"".b
      encoding = @source.encoding
      heredoc = literal.heredoc
      base = nil
      unicode = false
      while (byte = peek)
        break if heredoc && heredoc_terminator(heredoc)
        break if literal.words && literal_space?(byte)
        break if byte == literal.closer && literal.nest.zero?
        break if literal.expand && @offset > start && byte == 35 && [36, 64, 123].include?(peek(1))

        if byte == literal.opener
          literal.nest += 1
        elsif byte == literal.closer
          literal.nest -= 1
        end

        continued = byte == 92 && (peek(1) == 10 || (peek(1) == 13 && peek(2) == 10))
        character_start = @offset
        escape = byte == 92 && (!heredoc || literal.expand)
        if escape
          escaped, unicode = consume_literal_escape(literal)
          encoding = Encoding::UTF_8 if unicode
          result << escaped
        else
          escaped = take_literal_character
          result << escaped
        end
        unless literal.regexp || escaped.ascii_only?
          base = mixed_encoding_base(base, unicode ? Encoding::UTF_8 : @source.encoding, character_start)
        end
        unicode = false
        if physical_line_start?
          resume_heredoc_line
          if heredoc
            # An escape such as \c that read the newline keeps the next line
            # in the current one, as parse.y nextc does.
            heredoc.continuation = continued || escape
            break if heredoc.indent.positive? || (heredoc.mode && continued)
          end
        end
      end
      # parse.y parser_str_new reads a non-ASCII string in a US-ASCII source
      # as ASCII-8BIT.
      encoding = Encoding::BINARY if encoding == Encoding::US_ASCII && !literal.regexp && !result.ascii_only?
      result.force_encoding(encoding)
    end

    # parse.y tokadd_string takes the encoding of the first non-ASCII part of
    # a string content, a \\u escape being UTF-8, and rejects a later part in
    # another one.
    def mixed_encoding_base(base, encoding, start)
      return encoding if base.nil? || base == encoding

      unicode = encoding == Encoding::UTF_8 ? encoding : base
      other = encoding == Encoding::UTF_8 ? base : encoding
      syntax("#{unicode.name} mixed within #{other.name} source", start)
    end

    def consume_literal_escape(literal)
      start = @offset
      take
      byte = peek
      unless byte
        return [missing_heredoc(literal.heredoc), false] if literal.heredoc

        kind = literal.words ? "list" : literal.regexp ? "regexp" : "string"
        return [syntax("unterminated #{kind} meets end of file", start), false]
      end

      if [10, 13].include?(byte) && (byte == 10 || peek(1) == 10)
        newline = take_literal_character
        if literal.words
          return [newline, false]
        elsif literal.expand
          return ["".b, false]
        end
        return ["\\".b << newline, false]
      end

      if literal.regexp
        return [consume_regexp_escape(literal, start), false]
      end
      if literal.expand
        if byte == 117
          take
          value = literal_unicode_escape(start, closer: literal.closer)
          return [value, !value.ascii_only?]
        end
        return [take_literal_character, false] if byte >= 128

        return [read_literal_escape(start).chr(Encoding::BINARY), false]
      end

      if byte == 92 || byte == literal.closer || byte == literal.opener || (literal.words && literal_space?(byte))
        [take_literal_character, false]
      else
        ["\\", false]
      end
    end

    def consume_regexp_escape(literal, start)
      byte = peek
      if [67, 77, 99].include?(byte)
        if @profile.on?(:lexer_normalizes_regexp_control_escapes)
          return format("\\x%02X", read_literal_escape(start))
        end

        return consume_legacy_regexp_control_escape(start)
      end
      if byte == literal.closer && !REGEXP_ESCAPED_TERMS.include?(byte.chr)
        return take_literal_character
      end
      if byte == 120 || (48..55).cover?(byte)
        read_literal_escape(start)
        return @bytes.byteslice(start, @offset - start)
      end

      take_literal_character
      if byte == 117
        if peek == 123
          take
          until peek.nil? || peek == literal.closer || peek == 10 || peek == 125
            take if peek == 92 && peek(1)
            take_literal_character
          end
          take if peek == 125
        else
          consume_literal_digits(4, 16)
        end
      end
      @bytes.byteslice(start, @offset - start)
    end

    def read_literal_escape(start, control: false, meta: false)
      byte = take
      return SIMPLE_ESCAPES.fetch(byte) if SIMPLE_ESCAPES.key?(byte)

      case byte
      when 48..55
        digits = byte.chr + consume_literal_digits(2, 8)
        digits.to_i(8) & 255
      when 120
        digits = consume_literal_digits(2, 16)
        syntax("invalid hex escape", start) if digits.empty?
        digits.to_i(16)
      when 77, 67, 99
        modifier = byte == 77 ? :meta : :control
        if (modifier == :meta ? meta : control) || (byte != 99 && take != 45)
          return syntax("Invalid escape character syntax", start)
        end
        value = read_modified_escape(start, control: control || modifier == :control, meta: meta || modifier == :meta)
        if modifier == :meta
          value | 128
        elsif value == 63
          127
        else
          value & 159
        end
      when nil
        syntax("Invalid escape character syntax", start)
      else
        byte
      end
    end

    def read_modified_escape(start, control:, meta:)
      byte = take
      if byte == 92
        return syntax("Invalid escape character syntax", start) if [85, 117].include?(peek)

        return read_literal_escape(start, control: control, meta: meta)
      end
      if !byte || byte >= 127 || (byte < 32 && !literal_space?(byte))
        return syntax("Invalid escape character syntax", start)
      end
      byte
    end

    def literal_unicode_escape(start, closer: nil, single: false)
      characters = +"".b
      if peek == 123
        take
        return "".b if peek == 125 && take

        count = 0
        loop do
          take while literal_space?(peek) && peek != 10
          if peek == 125
            take
            break
          end
          if !peek || peek == 10 || peek == closer
            return syntax("unterminated Unicode escape", start)
          end

          digits = consume_literal_digits(nil, 16)
          return syntax("invalid Unicode escape", start) if digits.empty? || digits.length > 6

          count += 1
          return syntax("Multiple codepoints at single character literal", start) if single && count > 1

          characters << literal_codepoint(digits.to_i(16), start)
        end
      else
        digits = consume_literal_digits(4, 16)
        return syntax("invalid Unicode escape", start) unless digits.length == 4

        characters << literal_codepoint(digits.to_i(16), start)
      end
      characters
    end

    def literal_codepoint(codepoint, start)
      return syntax("invalid Unicode codepoint (too large)", start) if codepoint > 0x10FFFF
      return syntax("invalid Unicode codepoint", start) if (0xD800..0xDFFF).cover?(codepoint)

      codepoint.chr(Encoding::UTF_8).b
    end

    def consume_literal_digits(maximum, base)
      start = @offset
      while (!maximum || @offset - start < maximum) && (byte = peek)
        break unless (base == 8 ? (48..55).cover?(byte) : digit?(byte) || (65..70).cover?(byte) || (97..102).cover?(byte))

        take
      end
      @bytes.byteslice(start, @offset - start)
    end

    def take_literal_character
      byte = peek
      if byte == 13 && peek(1) == 10
        @offset += 2
        return "\n".b
      end
      return take.chr(Encoding::BINARY) if byte < 128

      encoding = @source.encoding
      character = @bytes.byteslice(@offset, 16).force_encoding(encoding).each_char.first
      unless character.valid_encoding?
        return syntax("invalid multibyte char (#{encoding.name})", @offset, @offset + character.bytesize)
      end

      @offset += character.bytesize
      character.b
    end

    def literal_space?(byte) = byte == 32 || (9..13).cover?(byte)
    def literal_alpha?(byte) = (65..90).cover?(byte) || (97..122).cover?(byte)
    def literal_alnum?(byte) = literal_alpha?(byte) || digit?(byte)
  end
end
