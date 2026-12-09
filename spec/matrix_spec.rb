# frozen_string_literal: true

require "yaml"

RSpec.describe "Ruby version matrix" do
  Dir[File.join(__dir__, "../corpus/matrix/*.yml")].sort.each do |file|
    YAML.safe_load_file(file).each do |name, entry|
      Syntrix.supported_versions.each do |version|
        it "#{name} on Ruby #{version}" do
          since, until_version, valid_again = entry.values_at("since", "until", "valid_again")
          valid = (since && since <= version && (!until_version || version < until_version)) ||
            (valid_again && valid_again <= version)
          result = Syntrix.check(entry.fetch("source"), ruby: version)
          expect(result.verdict).to eq(valid ? :valid : :invalid), result.diagnostics.map(&:message).join("\n")
        end
      end
    end
  end
end
