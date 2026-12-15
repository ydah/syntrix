# frozen_string_literal: true

module Syntrix
  Declaration = Data.define(:kind, :location)
  Lexeme = Data.define(:symbol, :value, :location)
end
