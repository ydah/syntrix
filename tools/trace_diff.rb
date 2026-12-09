# frozen_string_literal: true

require_relative "../lib/syntrix"

module TraceDiff
  def self.key(line)
    line&.chomp&.sub(/\tparse\.y:\d+\z/, "")&.sub(/\A(error\t\"end-of-input\")\t.*\z/, '\\1')
  end

  def self.first_difference(oracle, native)
    [oracle.length, native.length].max.times.find { |index| key(oracle[index]) != key(native[index]) }
  end

  def self.describe(oracle, native, difference)
    last = [oracle.length, native.length].max - 1
    ((difference - 5).clamp(0, last)..(difference + 5).clamp(0, last)).map do |index|
      flag = index == difference ? ">" : " "
      ["#{flag} #{index + 1} CRuby   #{oracle[index]&.chomp || '(end of trace)'}",
        "#{flag} #{index + 1} Syntrix #{native[index]&.chomp || '(end of trace)'}"].join("\n")
    end.join("\n")
  end

  def self.native_trace(source, version)
    trace = []
    Syntrix::NativeBackend.parse(source, version, trace: trace)
    trace
  rescue Syntrix::Lexer::LexError, Syntrix::Actions::SemanticError => error
    trace << ["error", error.message].join("\t")
  end
end

if $PROGRAM_NAME == __FILE__
  version, path = ARGV
  unless ARGV.length == 2 && Syntrix::Targets::GRAMMARS.value?(version)
    abort "Usage: ruby tools/trace_diff.rb VERSION FILE"
  end

  corpus = File.expand_path(ENV.fetch("SYNTRIX_CORPUS", "corpus/generated"))
  path = File.join(corpus, path) unless File.file?(path)
  relative = File.expand_path(path).delete_prefix("#{corpus}/")
  oracle_root = ENV.fetch("ORACLE_ROOT", File.expand_path("~/syntrix-oracle"))
  oracle_path = ENV.fetch("SYNTRIX_ORACLE_TRACE") do
    File.join(oracle_root, "traces", version, "#{relative}.trace")
  end
  abort "No CRuby trace at #{oracle_path}" unless File.file?(oracle_path)

  oracle = File.binread(oracle_path).lines
  native = TraceDiff.native_trace(File.binread(path), version)
  difference = TraceDiff.first_difference(oracle, native)
  abort TraceDiff.describe(oracle, native, difference) if difference

  puts "#{path}: #{oracle.length} events match CRuby #{version}"
end
