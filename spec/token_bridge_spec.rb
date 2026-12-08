# frozen_string_literal: true

require "yaml"

RSpec.describe Syntrix::TokenBridge do
  it "handles every token from the supported Prism releases" do
    types = File.readlines(File.join(__dir__, "fixtures/prism_token_types.txt"), chomp: true)
    config = File.join(Gem.loaded_specs.fetch("prism").full_gem_path, "config.yml")
    if File.file?(config)
      types |= YAML.safe_load_file(config).fetch("tokens").map { |token| token.fetch("name") }
    end

    expect(types.reject { |type| described_class.handles?(type.to_sym) }).to be_empty
  end

  it "rejects leading whitespace in an indented heredoc identifier for legacy targets" do
    expect(Syntrix.check("<<-'  END'\ntext\n  END\n", ruby: "2.6").verdict).to eq(:invalid)
    expect(Syntrix.check("<<~\"\tEND\"\ntext\n\t\tEND\n", ruby: "3.2").verdict).to eq(:invalid)
  end

  it "accepts a quoted identifier with leading whitespace when indentation is disabled" do
    expect(Syntrix.check("<<'  END'\ntext\n  END\n", ruby: "2.6")).to be_valid
  end

  it "rejects a newline delimiter in legacy word and symbol lists" do
    expect(Syntrix.check("%w\nfoo bar\n", ruby: "2.6").verdict).to eq(:invalid)
    expect(Syntrix.check("%I\r\nfoo bar\r\n", ruby: "3.2").verdict).to eq(:invalid)
  end

  it "accepts continued words split into fragments by a heredoc" do
    expect(Syntrix.check("p <<-A, %w[j\\\ni\nA\nj next]\n", ruby: "2.6")).to be_valid
    expect(Syntrix.check("p <<-A, %i[j\\\ni\nA\nj next]\n", ruby: "2.6")).to be_valid
  end
end
