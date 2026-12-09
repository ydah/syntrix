# frozen_string_literal: true

require_relative "syntrix/version"
require_relative "syntrix/targets"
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
