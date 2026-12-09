# frozen_string_literal: true

module Syntrix
  Result = Data.define(:verdict, :diagnostics) do
    def initialize(verdict:, diagnostics:)
      super(verdict: verdict, diagnostics: diagnostics.dup.freeze)
    end

    def valid? = verdict == :valid
  end
end
