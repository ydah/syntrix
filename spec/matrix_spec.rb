# frozen_string_literal: true

require "yaml"

RSpec.describe "Ruby version matrix" do
  Dir[File.join(__dir__, "../corpus/matrix/*.yml")].sort.each do |file|
    YAML.safe_load_file(file).each do |name, entry|
      Syntrix::Targets::GRAMMARS.each do |version, grammar|
        it "#{name} on Ruby #{version}" do
          since, until_version, valid_again = entry.values_at("since", "until", "valid_again")
          valid = (since && since <= version && (!until_version || version < until_version)) ||
            (valid_again && valid_again <= version)
          source = entry.fetch("source")
          result = if Syntrix::Targets::LEGACY.key?(version)
            Syntrix.check(source, ruby: version)
          else
            Syntrix::NativeBackend.check(source, grammar)
          end
          expect(result.verdict).to eq(valid ? :valid : :invalid), result.diagnostics.map(&:message).join("\n")
        end
      end
    end
  end
end
