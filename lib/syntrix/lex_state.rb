# frozen_string_literal: true

module Syntrix
  # The parser and the lexer both read and change these fields, as parse.y does through parser_params.
  class LexState
    module Bits
      EXPR_NONE = 0
      EXPR_BEG = 1
      EXPR_END = 2
      EXPR_ENDARG = 4
      EXPR_ENDFN = 8
      EXPR_ARG = 16
      EXPR_CMDARG = 32
      EXPR_MID = 64
      EXPR_FNAME = 128
      EXPR_DOT = 256
      EXPR_CLASS = 512
      EXPR_LABEL = 1024
      EXPR_LABELED = 2048
      EXPR_FITEM = 4096
      EXPR_VALUE = EXPR_BEG
      EXPR_BEG_ANY = EXPR_BEG | EXPR_MID | EXPR_CLASS
      EXPR_ARG_ANY = EXPR_ARG | EXPR_CMDARG
      EXPR_END_ANY = EXPR_END | EXPR_ENDARG | EXPR_ENDFN
    end
    include Bits

    STATE_NAMES = %w[BEG END ENDARG ENDFN ARG CMDARG MID FNAME DOT CLASS LABEL LABELED FITEM].freeze

    attr_reader :state
    attr_accessor :command_start, :paren_nest, :lpar_beg, :brace_nest, :in_kwarg, :in_argdef

    def initialize(trace: nil)
      @trace = trace
      @state = EXPR_NONE
      @command_start = true
      @paren_nest = 0
      @brace_nest = 0
      @lpar_beg = -1
      @in_kwarg = false
      @in_argdef = false
      @cond = 0
      @cmdarg = 0
    end

    def state!(bits, line)
      @trace << ["state", state_name(@state), state_name(bits), "parse.y:#{line}"].join("\t") if @trace
      @state = bits
    end

    def bitstack(kind) = kind == :cond ? @cond : @cmdarg

    def change_stack(kind, operation, line, value = nil)
      bits = bitstack(kind)
      bits = case operation
             when :push then (bits << 1) | value
             when :pop then bits >> 1
             when :lexpop then (bits >> 1) | (bits & 1)
             when :set then value
             end
      kind == :cond ? @cond = bits : @cmdarg = bits
      @trace << [kind, operation, bits.to_s(2), "parse.y:#{line}"].join("\t") if @trace
      bits
    end

    private

    def state_name(bits)
      return "NONE" if bits.zero?

      STATE_NAMES.each_index.filter_map { |index| STATE_NAMES[index] if bits[index] == 1 }.join("|")
    end
  end
end
