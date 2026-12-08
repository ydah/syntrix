# frozen_string_literal: true

require "yaml"

path = ARGV.fetch(0) { abort "Usage: ruby tools/update_prism_token_types.rb PRISM_CONFIG_YML..." }
tokens = [path, *ARGV.drop(1)].flat_map do |config|
  YAML.safe_load_file(config).fetch("tokens").map { |token| token.fetch("name") }
end
File.write(File.expand_path("../spec/fixtures/prism_token_types.txt", __dir__), tokens.uniq.sort.join("\n") << "\n")
