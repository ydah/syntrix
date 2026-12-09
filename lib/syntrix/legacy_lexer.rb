# frozen_string_literal: true

module Syntrix
  class Lexer
    private

    def consume_legacy_regexp_control_escape(start)
      raw = +"".b
      control = meta = false
      loop do
        byte = take
        case byte
        when 67, 77, 99
          if (byte == 77 ? meta : control) || (byte != 99 && !take_if(45))
            syntax("Invalid escape character syntax", start)
          end
          # Ruby 3.0 leaves duplicate \C- checks to the regexp compiler.
          control = true if byte == 99
          meta = true if byte == 77
          raw << "\\" << byte
          raw << "-" if byte != 99
          next if take_if(92)

          byte = take
          syntax("Invalid escape character syntax", start) unless byte
          return raw << (byte == 13 && take_if(10) ? 10 : byte)
        when 48..55
          return raw << "\\" << byte << consume_literal_digits(2, 8)
        when 120
          digits = consume_literal_digits(2, 16)
          syntax("invalid hex escape", start) if digits.empty?
          return raw << "\\x" << digits
        when nil
          syntax("Invalid escape character syntax", start)
        else
          return raw if byte == 10 || (byte == 13 && take_if(10))

          return raw << "\\" << byte
        end
      end
    end
  end
end
