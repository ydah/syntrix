# frozen_string_literal: true

module Syntrix
  class Source
    Location = Data.define(:source, :start_offset, :end_offset, :end_on_previous_line) do
      def initialize(source:, start_offset:, end_offset:, end_on_previous_line: end_offset > start_offset)
        super
      end

      def start_line = source.line(start_offset)
      def end_line = source.line(end_offset)
      def start_column = source.column(start_offset)
      def end_column = source.column(end_offset)
      def length = end_offset - start_offset
      def slice = source.bytes.byteslice(start_offset, length)
      def trace_range
        first = source.trace_position(start_offset)
        last = source.trace_position(end_offset, ending: end_on_previous_line)
        "#{first}-#{last}"
      end
    end

    attr_reader :bytes
    attr_accessor :encoding

    def initialize(source)
      @encoding = Encoding::UTF_8
      @bytes = source.b.freeze
      @line_starts = [0]
      offset = 0
      while (newline = @bytes.index("\n", offset))
        offset = newline + 1
        @line_starts << offset
      end
    end

    def line(offset)
      @line_starts.bsearch_index { |start| offset < start } || @line_starts.length
    end

    def column(offset)
      offset - @line_starts.fetch(line(offset) - 1)
    end

    def trace_position(offset, ending: false)
      if offset.positive? && (ending || offset == @bytes.bytesize) && @bytes.getbyte(offset - 1) == 10
        "#{line(offset - 1)}.#{column(offset - 1) + 1}"
      else
        "#{line(offset)}.#{column(offset)}"
      end
    end

    def location(first, last, end_on_previous_line: last > first)
      Location.new(self, first, last, end_on_previous_line)
    end
  end

  Lexeme = Data.define(:symbol, :value, :location)
end
