# frozen_string_literal: true

require "fileutils"
require "json"
require "tmpdir"
require "yaml"
require_relative "../lib/syntrix"

module Corpus
  ROOT = File.expand_path("..", __dir__).freeze
  RUBY_REPO = ENV.fetch("SYNTRIX_RUBY_REPO", "https://github.com/ruby/ruby.git")
  FLEXR_REPO = ENV.fetch("SYNTRIX_FLEXR_REPO", "https://github.com/ydah/flexr.git")
  FLEXR_COMMIT = "30dc6d5a9b3a4e6fe7f7389a90f23f7c8942040e"
  NEW_RUBY = { "tag" => "v3_4_9", "commit" => "76cca827ab52ab1d346a728f068d5b8da3e2952b" }.freeze
  FLEXR_EXAMPLES = %w[json toml graphql sql ruby_subset].freeze
  MUTATION_VERSION = "3.3.14"
  MUTATIONS = 2_000

  def self.build(output)
    output = File.expand_path(output)
    FileUtils.mkdir_p(File.dirname(output))
    Dir.mktmpdir("syntrix-corpus", File.dirname(output)) do |scratch|
      corpus = File.join(scratch, "corpus")
      matrix(corpus)
      tables = JSON.parse(File.read(File.join(ROOT, "data/tables/manifest.json"))).fetch("tables")
      tables.each { |version, source| stdlib(source, File.join(corpus, "stdlib", version)) }
      stdlib(NEW_RUBY, File.join(corpus, "stdlib", "3.4.9"))
      mutate(corpus)
      flexr(corpus)

      FileUtils.mkdir_p(output)
      files = Dir.glob("**/*.rb", base: corpus).sort
      manifest = File.join(output, "manifest.json")
      previous = File.file?(manifest) ? JSON.parse(File.read(manifest)) : []
      stale = (Dir.glob("**/*.rb", base: output) & previous) - files
      stale.each { |path| File.delete(File.join(output, path)) }
      FileUtils.cp_r(Dir.glob(File.join(corpus, "*")), output)
      File.write(manifest, JSON.generate(files) << "\n")
    end
  end

  def self.matrix(corpus)
    dest = File.join(corpus, "matrix")
    FileUtils.mkdir_p(dest)
    Dir[File.join(ROOT, "corpus/matrix/*.yml")].sort.each do |file|
      YAML.safe_load_file(file).each do |name, entry|
        File.write(File.join(dest, "#{name}.rb"), entry.fetch("source"))
      end
    end
  end

  def self.stdlib(source, destination)
    Dir.mktmpdir("syntrix-stdlib") do |checkout|
      system("git", "-c", "advice.detachedHead=false", "clone", "--quiet", "--depth", "1", "--branch",
        source.fetch("tag"), "--filter=blob:none", "--sparse", "--no-local", "--", RUBY_REPO, checkout, exception: true)
      commit = IO.popen(["git", "-C", checkout, "rev-parse", "HEAD"], &:read).strip
      abort "#{source.fetch("tag")} does not point to #{source.fetch("commit")}" unless $?.success? && commit == source.fetch("commit")

      system("git", "-C", checkout, "sparse-checkout", "set", "lib", exception: true)
      FileUtils.mkdir_p(destination)
      Dir.glob("lib/**/*.rb", base: checkout).sort.each do |path|
        target = File.join(destination, path.delete_prefix("lib/"))
        FileUtils.mkdir_p(File.dirname(target))
        FileUtils.cp(File.join(checkout, path), target)
      end
    end
  end

  def self.mutate(corpus)
    input = File.join(corpus, "stdlib", "3.4.9")
    directory = File.join(corpus, "mutants")
    FileUtils.mkdir_p(directory)
    random = Random.new(42)
    mutant = 0
    Dir.glob("**/*.rb", base: input).sort.shuffle(random: random).each do |path|
      source = File.binread(File.join(input, path))
      tokens = mutation_spans(source)
      next if tokens.length < 5

      5.times do |index|
        selection = tokens.sample(random: random)
        range = selection.start_offset...selection.end_offset
        replacement = case index % 3
                      when 0 then ""
                      when 1 then source.byteslice(range) * 2
                      when 2
                        other = tokens.sample(random: random)
                        source.byteslice(other.start_offset, other.length)
                      end
        mutated = source.dup
        mutated[range] = replacement
        mutant += 1
        File.binwrite(File.join(directory, format("m%04d.rb", mutant)), mutated)
      end
      break if mutant == MUTATIONS
    end
    abort "Expected #{MUTATIONS} mutations, got #{mutant}" unless mutant == MUTATIONS
  end

  def self.mutation_spans(source)
    tokens = []
    outcome = Syntrix::NativeBackend.parse(source, MUTATION_VERSION, tokens: tokens)
    return [] unless outcome.verdict == :valid

    tokens.filter_map do |token|
      next if token.symbol == "END_OF_INPUT" || token.symbol == "'\\n'"

      token.location if token.location.length.positive?
    end.uniq
  rescue Syntrix::Lexer::LexError, Syntrix::Actions::SemanticError
    []
  end
  private_class_method :mutation_spans

  def self.flexr(corpus)
    Dir.mktmpdir("syntrix-flexr") do |checkout|
      system("git", "init", "--quiet", checkout, exception: true)
      system("git", "-C", checkout, "fetch", "--quiet", "--depth", "1", "--", FLEXR_REPO, FLEXR_COMMIT, exception: true)
      system("git", "-C", checkout, "checkout", "--quiet", "--detach", "FETCH_HEAD", exception: true)

      %w[2.5 3.0].each do |version|
        dest = File.join(corpus, "flexr", version)
        FileUtils.mkdir_p(dest)
        FLEXR_EXAMPLES.each do |example|
          system(RbConfig.ruby, "-Ilib", "-r", File.join(__dir__, "flexr_oracle_input.rb"),
            "exe/flexr", "generate", "examples/#{example}/lexer.flexr.rb",
            "--standalone", "--target-ruby", version, "--output", File.join(dest, "#{example}.rb"),
            chdir: checkout, exception: true)
        end
      end
    end
  end
end

if $PROGRAM_NAME == __FILE__
  Corpus.build(ARGV.fetch(0, "corpus/generated"))
end
