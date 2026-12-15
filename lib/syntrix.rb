# frozen_string_literal: true

require_relative "syntrix/version"
require_relative "syntrix/targets"
require_relative "syntrix/native_backend"

module Syntrix
  def self.supported_versions = Targets::VERSIONS

  def self.minimum_version(source)
    supported_versions.find { |version| check(source, ruby: version).valid? }
  end

  def self.parse(source, ruby:, path: "(source)")
    tokens = []
    declarations = []
    result = NativeBackend.check(source, Targets.resolve(ruby), path: path, tokens: tokens, declarations: declarations)
    if result.valid?
      # parse.y reports EOF on the opener line when a heredoc ends the file.
      if tokens.last.location.is_a?(Lexer::HeredocEOFLocation)
        location = tokens.last.location.source.location(source.bytesize, source.bytesize)
        tokens[-1] = tokens.last.with(location: location)
      end
      declarations.sort_by! { |declaration| declaration.location.start_offset }
    else
      tokens.clear
      declarations.clear
    end
    ParseResult.new(result.verdict, result.diagnostics, tokens.freeze, declarations.freeze)
  end

  def self.check(source, ruby:, path: "(source)")
    NativeBackend.check(source, Targets.resolve(ruby), path: path)
  end
end
