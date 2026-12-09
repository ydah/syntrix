# frozen_string_literal: true

require_relative "../tools/build_corpus"

RSpec.describe Corpus do
  it "recreates seeded mutations for code with a local variable in a compound assignment" do
    stub_const("Corpus::MUTATIONS", 5)
    source = "x += x /2 # retain\nz = x + 1\n__END__\nkeep this data\n"

    Dir.mktmpdir("syntrix-corpus-spec") do |scratch|
      runs = %w[first second].map do |name|
        corpus = File.join(scratch, name)
        seed = File.join(corpus, "stdlib", "3.4.9", "example.rb")
        FileUtils.mkdir_p(File.dirname(seed))
        File.binwrite(seed, source)

        expect { Corpus.mutate(corpus) }.not_to raise_error
        Dir.glob(File.join(corpus, "mutants", "m*.rb")).sort.map { |path| File.binread(path) }
      end

      expect(runs[0]).to eq(runs[1])
      expect(runs[0].size).to eq(5)
      expect(runs[0]).to all(include("# retain\n", "\n__END__\nkeep this data\n"))
    end
  end
end
