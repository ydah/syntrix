# frozen_string_literal: true

module Syntrix
  ParseResult = Data.define(:verdict, :diagnostics, :tokens, :declarations) do
    def valid? = verdict == :valid
  end

  Result = Data.define(:verdict, :diagnostics) do
    def initialize(verdict:, diagnostics:)
      super(verdict: verdict, diagnostics: diagnostics.dup.freeze)
    end

    def valid? = verdict == :valid
  end
end
