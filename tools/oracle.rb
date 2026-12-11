# frozen_string_literal: true

$VERBOSE = nil

root = ARGV.fetch(0)
Dir.chdir(root) do
  Dir.glob("**/*.rb").sort.each do |path|
    $stderr.puts "COMPILING #{path}"
    begin
      RubyVM::InstructionSequence.compile_file(path)
      puts "#{path}\tOK\t"
    rescue SyntaxError, EncodingError => error
      message = error.message.lines.first.to_s.strip.tr("\t", " ")
      puts "#{path}\tNG\t#{message}"
    end
  end
end
