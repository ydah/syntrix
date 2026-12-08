# frozen_string_literal: true

require "prism"
require_relative "syntrix/version"

module Syntrix
  class Error < StandardError; end
end

require_relative "syntrix/targets"
require_relative "syntrix/table"
require_relative "syntrix/source"
require_relative "syntrix/parser"
require_relative "syntrix/lexer"
require_relative "syntrix/actions"
require_relative "syntrix/token_bridge"
require_relative "syntrix/recognizer"
require_relative "syntrix/diagnostic"
require_relative "syntrix/result"
require_relative "syntrix/rules"
require_relative "syntrix/prism_errors"
require_relative "syntrix/prism_backend"
require_relative "syntrix/native_features"
require_relative "syntrix/native_backend"

module Syntrix
  def self.supported_versions = Targets::VERSIONS

  def self.minimum_version(source)
    supported_versions.find { |version| check(source, ruby: version).valid? }
  end

  def self.check(source, ruby:, path: "(source)")
    series, version, legacy = Targets.resolve(ruby)
    engine = ENV["SYNTRIX_ENGINE"]
    if engine == "native" || (engine != "prism" && Targets::NATIVE.include?(series))
      return NativeBackend.check(source, Targets::GRAMMARS.fetch(series))
    end
    return PrismBackend.check(source, series, version, path) unless legacy

    parsed, lexed = PrismBackend.parse_classic(source, PrismBackend::VERSION, path)
    ast = parsed.value.first
    table = Table.fetch(version)
    bridge = TokenBridge.new(table.terms)
    outcome = Recognizer.new(table).check(bridge.tokens(lexed))
    if outcome.verdict == :inconclusive
      diagnostic = Diagnostic.at(outcome.token.location, code: "SX-I001", severity: :error,
        message: "Recognition exceeded 64 distinct parser stacks")
      return Result.new(verdict: :inconclusive, diagnostics: [diagnostic])
    end

    hits = Rules.find(ast, series)
    diagnostics = []
    rejected = outcome.verdict == :invalid
    if rejected
      location = outcome.token&.location
      expected = outcome.expected
      expected_names = expected.map { |symbol| table.names.fetch(table.terms.fetch(symbol)) }
      hit = Rules.explanation(hits, location)
      if hit
        diagnostics << Diagnostic.for_rule(hit, series, expected: expected, expected_names: expected_names)
        hits.delete(hit)
      else
        diagnostics << Diagnostic.at(location, code: "SX-E001", severity: :error,
          message: "Unexpected #{outcome.token&.type || "end of input"} in Ruby #{series}",
          expected: expected, expected_names: expected_names)
      end
    end
    diagnostics.concat(hits.map { |hit| Diagnostic.for_rule(hit, series) })
    errors = rejected ? parsed.errors : PrismErrors.filter(parsed.errors, series, ast)
    errors.each do |error|
      diagnostics << PrismBackend.diagnostic(error)
    end

    verdict = diagnostics.any? { |diagnostic| diagnostic.severity == :error } ? :invalid : :valid
    Result.new(verdict: verdict, diagnostics: diagnostics)
  rescue TokenBridge::UnmappedToken => error
    diagnostic = Diagnostic.at(error.location, code: error.code, severity: :error, message: error.message)
    Result.new(verdict: error.code == "SX-E900" ? :inconclusive : :invalid, diagnostics: [diagnostic])
  end

end
