# frozen_string_literal: true

require_relative "actions"
require_relative "compile_checks"
require_relative "diagnostic"
require_relative "lexer"
require_relative "native_features"
require_relative "parser"
require_relative "profile"
require_relative "result"
require_relative "rules"
require_relative "table"
require_relative "targets"

module Syntrix
  module NativeBackend
    REFERENCE = Targets::GRAMMARS.fetch("4.0")

    def self.parse(source, version, trace: nil, features: nil, tokens: nil, declarations: nil, path: "(source)")
      table = Table.fetch(version)
      lexer = Lexer.new(source, version: version, trace: trace)
      actions = Actions.new(lex_state: lexer.lex_state, scope: lexer.scope, profile: lexer.profile, path: path, declarations: declarations)
      reduce = if features&.active?
        features.scope = lexer.scope
        ->(rule) do
          features.call(rule)
          actions.call(rule)
        end
      else
        actions
      end
      Parser.new(table, trace: trace, reduce: reduce).parse(lexer, tokens: tokens)
    end

    def self.check(source, version, path: "(source)", tokens: nil, declarations: nil)
      series = version.split(".", 3).first(2).join(".")
      features = NativeFeatures.new(series, warnings_only: true)
      outcome = parse(source, version, features: features, path: path, tokens: tokens, declarations: declarations)
      warnings = features.hits.map { |hit| Diagnostic.for_rule(hit, series) }
      if outcome.verdict == :valid
        violation = CompileChecks.check(outcome.value, VersionProfile.new(version))
        return Result.new(verdict: :valid, diagnostics: warnings) unless violation

        diagnostic = Diagnostic.at(violation.location, code: "SX-E004", severity: :error, message: violation.message)
        return Result.new(verdict: :invalid, diagnostics: [diagnostic, *warnings])
      end

      location = outcome.token&.location
      table = Table.fetch(version)
      symbol = outcome.token&.symbol
      terminal = symbol && table.terms[symbol]
      name = terminal ? table.names.fetch(terminal) : symbol || "end of input"
      expected_names = outcome.expected.map { |expected| table.names.fetch(table.terms.fetch(expected)) }
      hit = explain(source, series, location) if outcome.verdict == :invalid && Targets.before?(series, REFERENCE)
      diagnostic = hit ? Diagnostic.for_rule(hit, series, expected: outcome.expected, expected_names: expected_names) : Diagnostic.at(location,
        code: outcome.verdict == :invalid ? "SX-E001" : "SX-E900", severity: :error,
        message: "Unexpected #{name} in Ruby #{version}", expected: outcome.expected,
        expected_names: expected_names)
      Result.new(verdict: outcome.verdict, diagnostics: [diagnostic, *warnings])
    rescue Lexer::LexError, Actions::SemanticError => error
      code = error.is_a?(Lexer::LexError) ? "SX-E002" : "SX-E004"
      hit = explain(source, series, error.location) if error.message == "void value expression" && Targets.before?(series, "2.7")
      diagnostic = hit ? Diagnostic.for_rule(hit, series) :
        Diagnostic.at(error.location, code: code, severity: :error, message: error.message)
      Result.new(verdict: :invalid, diagnostics: [diagnostic])
    end

    def self.explain(source, series, rejected)
      features = NativeFeatures.new(series)
      parse(source, REFERENCE, features: features)
      Rules.explanation(features.hits, rejected)
    rescue Lexer::LexError, Actions::SemanticError
      Rules.explanation(features.hits, rejected)
    end
    private_class_method :explain
  end
end
