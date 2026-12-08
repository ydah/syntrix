# frozen_string_literal: true

require "bundler/gem_tasks"
require "rspec/core/rake_task"

RSpec::Core::RakeTask.new(:spec)
task default: :spec

namespace :tables do
  desc "Build the bundled Ruby syntax tables"
  task :build do
    require_relative "tools/build_tables"
    TableBuilder.write_all("data/tables")
  end

  desc "Check that the bundled tables match a fresh build"
  task :verify do
    require_relative "tools/build_tables"
    require "tmpdir"

    Dir.mktmpdir("syntrix-tables") do |directory|
      TableBuilder.write_all(directory)
      patterns = %w[*.txt manifest.json]
      paths = Dir.glob(patterns, base: directory).sort
      abort "Bundled table filenames differ" unless paths == Dir.glob(patterns, base: "data/tables").sort
      paths.each do |path|
        abort "#{path} differs from a fresh build" unless FileUtils.compare_file(
          File.join(directory, path), File.join("data/tables", path)
        )
      end
      calc = "spec/fixtures/calc.y"
      table, = TableBuilder.build(File.read(calc), calc, nil)
      abort "calc.txt differs from a fresh build" unless File.binread("spec/fixtures/calc.txt") == TableBuilder.dump(table)
    end
    puts "Bundled tables match a fresh build"
  end
end

namespace :corpus do
  desc "Build the corpus for comparison against CRuby"
  task :build do
    ruby "tools/build_corpus.rb", ENV.fetch("SYNTRIX_CORPUS", "corpus/generated")
  end
end

namespace :oracle do
  desc "Compare Syntrix with the CRuby oracle results"
  task :compare do
    ruby "tools/compare_oracle.rb", ENV.fetch("SYNTRIX_CORPUS", "corpus/generated"),
      ENV.fetch("SYNTRIX_ORACLE_RESULTS", "tmp/oracle/results")
  end
end

desc "Measure warm recognition and cold grammar reads"
task :bench do
  require_relative "lib/syntrix"

  files = [ENV.fetch("OPTPARSE", "corpus/bench/optparse.rb"),
    ENV.fetch("FLEXR_OUTPUT", "corpus/generated/flexr/2.5/ruby_subset.rb")]
  files.each do |file|
    source = File.binread(file)
    abort "Ruby 2.5 rejected #{file}" unless Syntrix.check(source, ruby: "2.5").valid?

    samples = Array.new(5) do
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      10.times { Syntrix.check(source, ruby: "2.5") }
      Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
    end
    milliseconds = samples.sort[2] * 100_000 / source.each_line.count
    puts format("%s: %.2f ms per 1,000 lines (median of five batches of ten checks)", file, milliseconds)
  end
  Syntrix::Targets::GRAMMARS.each_value do |version|
    path = Syntrix::Table.path(version)
    samples = Array.new(5) do
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      Syntrix::Table.read(path)
      Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
    end
    puts format("Ruby %s table: %.2f ms (median of five loads)", version, samples.sort[2] * 1_000)
  end
end
