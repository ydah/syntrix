# frozen_string_literal: true

require_relative "errors"

module Syntrix
  module Targets
    GRAMMARS = Ractor.make_shareable({
      "2.5" => "2.5.9", "2.6" => "2.6.10", "2.7" => "2.7.8",
      "3.0" => "3.0.7", "3.1" => "3.1.7", "3.2" => "3.2.11",
      "3.3" => "3.3.14", "3.4" => "3.4.13",
      "4.0" => "4.0.10", "4.1" => "4.1.0-preview2"
    })
    VERSIONS = GRAMMARS.keys.freeze

    def self.resolve(version)
      return version if GRAMMARS.value?(version)

      if version.is_a?(String) && (match = /\A(\d+\.\d+)(?:\.\d+)?\z/.match(version))
        series = match[1]
        grammar = GRAMMARS[series]
        return grammar if grammar && (version == series || !before?(series, "3.3"))
      end
      raise UnsupportedVersion, "Unsupported Ruby version #{version.inspect}"
    end

    def self.before?(version, other)
      (series_numbers(version) <=> series_numbers(other)).negative?
    end

    def self.series_numbers(version) = version.split(".", 3).first(2).map(&:to_i)
    private_class_method :series_numbers
  end
end
