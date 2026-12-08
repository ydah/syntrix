# frozen_string_literal: true

require "flexr"
require "flexr/source/legacy_ruby"

# The oracle checks the generated source. Skip Flexr's validator so it
# cannot filter the input to the oracle or activate another Ruby parser.
module OracleInput
  def initialize(version)
    @version = version
  end

  def validate_syntax!(*, **)
  end
end

Flexr::Source::LegacyRuby.prepend(OracleInput)
