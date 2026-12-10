# frozen_string_literal: true

module Syntrix
  class Lexer
    NUMERIC_STATE_LINES = Ractor.make_shareable({
      "2.5.9" => [7584, 6950], "2.6.10" => [6947, 6306], "2.7.8" => [8142, 7498],
      "3.0.7" => [8378, 7680], "3.1.7" => [8528, 7822], "3.2.11" => [9065, 8342],
      "3.3.14" => [9662, 8943], "3.4.13" => [9846, 9144], "4.0.10" => [9741, 9035],
      "4.1.0-preview2" => [9774, 9064]
    })
    NUMERIC_BASES = { 98 => 2, 100 => 10, 111 => 8, 120 => 16 }.freeze

    private

    def parse_numeric(start, leading_dot: false)
      enter, leave = NUMERIC_STATE_LINES.fetch(@profile.version)
      state!(EXPR_END, enter)

      base, prefixed = leading_dot ? [10, false] : numeric_base(start)
      first_digit = @offset
      decimal = base == 10 && !prefixed
      scan_numeric_digits(base, start, decimal)
      floating = leading_dot
      if decimal && peek == 46 && digit?(peek(1))
        @offset += 1
        scan_numeric_digits(10, start, true)
        floating = true
      end
      exponent = decimal && scan_exponent(start)
      floating ||= exponent

      digits_end = @offset
      rational, imaginary = number_suffix(exponent)
      if peek == 46 && digit?(peek(1)) && !@profile.on?(:lexer_leaves_fraction_to_dot)
        syntax("unexpected fraction part after numeric literal", start, @offset)
      end
      state!(@profile.on?(:lexer_numeric_ends_in_end_only) ? EXPR_END : EXPR_END | EXPR_ENDARG, leave)
      return if leading_dot

      if decimal && !floating && !rational && !imaginary && peek == 46 && peek(1).nil? &&
         @profile.on?(:lexer_loses_dot_after_integer_at_eof)
        @offset += 1
      end
      digits = @bytes.byteslice(first_digit...digits_end)
      symbol, value = numeric_literal(digits, base, floating, rational, imaginary)
      emit(symbol, start, value)
    end

    def numeric_base(start)
      return [10, false] unless peek == 48 && (following = peek(1))

      if (base = NUMERIC_BASES[following | 32])
        @offset += 2
        if base == 8
          syntax("numeric literal without digits", start, @offset + (peek ? 1 : 0)) unless digit?(peek)
        elsif !numeric_digit?(peek, base)
          syntax("numeric literal without digits", start, @offset)
        end
        [base, true]
      else
        [digit?(following) || following == 95 ? 8 : 10, false]
      end
    end

    def scan_exponent(start)
      marker = [69, 101].include?(peek)
      unless marker && (digit?(peek(1)) || [43, 45].include?(peek(1)))
        @offset += 1 if marker && !peek(1) && !@profile.on?(:lexer_rewinds_incomplete_exponent)
        return false
      end

      @offset += 1
      if [43, 45].include?(peek)
        sign = take.chr
        trailing_numeric_character(sign, start, true) unless digit?(peek)
      end
      scan_numeric_digits(10, start, true)
      true
    end

    def numeric_literal(digits, base, floating, rational, imaginary)
      symbol, value = if rational
        ["tRATIONAL", floating ? digits.to_r : Rational(digits.to_i(base))]
      elsif floating
        ["tFLOAT", digits.to_f]
      else
        ["tINTEGER", digits.to_i(base)]
      end
      imaginary ? ["tIMAGINARY", Complex(0, value)] : [symbol, value]
    end

    def scan_numeric_digits(base, start, decimal)
      separator = false
      loop do
        byte = peek
        if numeric_digit?(byte, base)
          separator = false
        elsif base == 8 && digit?(byte)
          syntax("Invalid octal digit", start, @offset + 1)
        elsif byte == 95 && !separator
          separator = true
        else
          break
        end
        @offset += 1
      end

      trailing_numeric_character("_", start, decimal) if separator
    end

    def numeric_digit?(byte, base)
      return false unless byte
      return byte - 48 < base if byte.between?(48, 57)

      base == 16 && (byte | 32).between?(97, 102)
    end

    def number_suffix(exponent)
      start = @offset
      rational = !exponent && take_if(114)
      imaginary = take_if(105)
      if identifier?(peek)
        @offset = start
        [false, false]
      else
        [rational, imaginary]
      end
    end

    def trailing_numeric_character(character, start, decimal)
      finish = @offset
      if decimal
        case peek
        when 46 then finish += 1
        when 69, 101 then finish -= 1
        end
      end
      opening = @profile.on?(:lexer_uses_single_quotes_in_errors) ? "'" : "`"
      syntax("trailing #{opening}#{character}' in number", start, finish)
    end
  end
end
