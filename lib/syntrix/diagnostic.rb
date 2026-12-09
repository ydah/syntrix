# frozen_string_literal: true

module Syntrix
  Diagnostic = Data.define(:code, :severity, :message, :range, :line, :column, :expected, :expected_names, :feature, :since) do
    def initialize(code:, severity:, message:, range:, line:, column:, expected: [], expected_names: [], feature: nil, since: nil)
      super(code: code.dup.freeze, severity: severity, message: message.dup.freeze,
        range: range.freeze, line: line, column: column,
        expected: expected.map { |name| name.dup.freeze }.freeze,
        expected_names: expected_names.map { |name| name.dup.freeze }.freeze,
        feature: feature, since: since&.dup&.freeze)
    end

    def self.at(location, **attributes)
      new(**attributes, range: location ? location.start_offset...location.end_offset : 0...0,
        line: location ? location.start_line : 1, column: location ? location.start_column : 0)
    end

    def self.for_rule(hit, series, expected: [], expected_names: [])
      rule = hit.rule
      code, message = if rule.severity == :warning
        ["SX-W001", "Ruby #{series} interprets #{rule.summary} differently. Its current behavior began in Ruby #{rule.since}."]
      else
        ["SX-E003", "Ruby #{series} does not accept #{rule.summary}. It was added in Ruby #{rule.since}."]
      end
      at(hit.location, code: code, severity: rule.severity, message: message,
        expected: expected, expected_names: expected_names, feature: rule.feature, since: rule.since)
    end
  end
end
