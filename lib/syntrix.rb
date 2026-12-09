# frozen_string_literal: true

module Syntrix
  class Error < StandardError; end
end

require_relative "syntrix/version"
require_relative "syntrix/targets"
require_relative "syntrix/table"
require_relative "syntrix/source"
require_relative "syntrix/parser"
require_relative "syntrix/lexer"
require_relative "syntrix/node"
require_relative "syntrix/actions"
require_relative "syntrix/diagnostic"
require_relative "syntrix/result"
require_relative "syntrix/rules"
require_relative "syntrix/native_features"
require_relative "syntrix/native_backend"

module Syntrix
  def self.supported_versions = Targets::VERSIONS

  def self.minimum_version(source)
    supported_versions.find { |version| check(source, ruby: version).valid? }
  end

  def self.check(source, ruby:, path: "(source)")
    NativeBackend.check(source, Targets.resolve(ruby), path: path)
  end
end
