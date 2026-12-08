# frozen_string_literal: true

module Syntrix
  module PrismBackend
    VERSION = "3.3.0"

    def self.check(source, series, version, path)
      if series == "3.3"
        parsed, = parse_classic(source, version, path)
        ast = parsed.value.first
      else
        parsed = Prism.parse(source, version: version, filepath: path)
        ast = parsed.value
      end
      hits = Rules.find(ast, series, warnings_only: true)
      errors = PrismErrors.filter(parsed.errors, series, ast).map { |error| diagnostic(error) }
      Result.new(verdict: errors.empty? ? :valid : :invalid,
        diagnostics: errors + hits.map { |hit| Diagnostic.for_rule(hit, series) })
    end

    def self.diagnostic(error)
      Diagnostic.at(error.location, code: "SX-E004", severity: :error, message: error.message)
    end

    def self.parse_classic(source, version, path)
      original_operators = {}
      loop do
        parsed = Prism.parse_lex(source, version: version, filepath: path)
        ast, lexed = parsed.value
        operators = ambiguous_divisions(ast, lexed)
        if operators.empty?
          lexed = lexed.map do |token, state|
            if token.type == :EQUAL && (original = original_operators[token.location.start_offset])
              token = original
            end
            [token, state]
          end unless original_operators.empty?
          return [parsed, lexed]
        end

        # Prism lexes the first operand before adding the local for a compound assignment.
        rewritten = source.b
        operators.each do |operator|
          offset = operator.location.start_offset
          length = operator.location.length
          original_operators[offset] = operator
          rewritten[offset, length] = "=".ljust(length)
        end
        source = rewritten.force_encoding(source.encoding)
      end
    end

    def self.ambiguous_divisions(ast, lexed)
      return [] unless lexed.any? { |token, _| token.type == :REGEXP_BEGIN }

      tokens = lexed.lazy.map(&:first).reject { |token| %i[COMMENT IGNORED_NEWLINE].include?(token.type) }
      candidates = {}
      tokens.each_cons(4) do |left, operator, right, regexp|
        next unless regexp.type == :REGEXP_BEGIN && regexp.value == "/" &&
          left.type == :IDENTIFIER && right.type == :IDENTIFIER && left.value == right.value &&
          TokenBridge::ASSIGNMENTS.include?(operator.type)

        candidates[operator.location.start_offset] = operator
      end
      return [] if candidates.empty?

      operators = []
      pending = [ast]
      until pending.empty?
        node = pending.pop
        if node.type == :local_variable_operator_write_node
          operator = candidates.delete(node.binary_operator_loc.start_offset)
          operators << operator if operator
        end
        pending.concat(node.compact_child_nodes)
      end
      operators
    end
    private_class_method :ambiguous_divisions

  end
end
