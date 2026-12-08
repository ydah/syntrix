# frozen_string_literal: true

module Syntrix
  class UnsupportedVersion < ArgumentError; end

  module Targets
    LEGACY = Ractor.make_shareable({
      "2.5" => "2.5.9", "2.6" => "2.6.10", "2.7" => "2.7.8",
      "3.0" => "3.0.7", "3.1" => "3.1.7", "3.2" => "3.2.11"
    })
    GRAMMARS = Ractor.make_shareable(LEGACY.merge({
      "3.3" => "3.3.14", "3.4" => "3.4.13",
      "4.0" => "4.0.10", "4.1" => "4.1.0-preview2"
    }))
    NATIVE = [].freeze

    MODERN = %w[3.3 3.4 4.0 4.1].select do |series|
      Prism.parse("", version: "#{series}.0")
      true
    rescue ArgumentError
      false
    end.freeze
    VERSIONS = (LEGACY.keys + MODERN).freeze

    def self.resolve(version)
      if version.is_a?(String) && (match = /\A(\d+\.\d+)(?:\.\d+)?\z/.match(version))
        series = match[1]
        patch = LEGACY[series]
        return [series, patch, true] if patch && (version == series || version == patch)
        return [series, version == series ? "#{series}.0" : version, false] if MODERN.include?(series)
      end
      raise UnsupportedVersion, "Unsupported Ruby version #{version.inspect}"
    end
  end
end
