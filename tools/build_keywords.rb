# frozen_string_literal: true

module KeywordBuilder
  BITS = %w[BEG END ENDARG ENDFN ARG CMDARG MID FNAME DOT CLASS LABEL LABELED FITEM]
  STATES = BITS.each_with_index.to_h { |name, bit| ["EXPR_#{name}", 1 << bit] }.merge("EXPR_VALUE" => 1).freeze
  RECORD = /\A([a-zA-Z_]\w*\??),\s*\{(\w+),\s*(\w+)\},\s*(\w+(?:\|\w+)*)\z/

  def self.read(source, path)
    records = source.split(/^%%\s*$/, 3).fetch(1)
    keywords = {}
    records.each_line do |line|
      line = line.strip
      next if line.empty?

      match = RECORD.match(line)
      raise ArgumentError, "Malformed keyword record in #{path}: #{line}" unless match

      word, terminal, modifier, flags = match.captures
      raise ArgumentError, "Duplicate keyword #{word} in #{path}" if keywords.key?(word)

      state = flags.split("|").reduce(0) { |bits, flag| bits | STATES.fetch(flag) }
      keywords[word] = [terminal, modifier, state]
    end
    keywords
  end

  def self.write(root)
    paths = Dir.glob(File.join(root, "grammars/*/defs/keywords")).sort
    abort "No CRuby keyword sources found" if paths.empty?

    versions = paths.to_h do |path|
      version = File.basename(File.dirname(File.dirname(path)))
      [version, read(File.read(path), path)]
    end
    unique = versions.values.uniq
    content = +"# frozen_string_literal: true\n\n"
    content << "# Generated from CRuby's defs/keywords by tools/build_keywords.rb.\n"
    content << "module Syntrix\n  module Keywords\n"
    content << "    tables = [\n"
    unique.each do |keywords|
      content << "      {\n"
      keywords.each { |word, entry| content << "        #{word.dump} => #{entry.inspect},\n" }
      content << "      },\n"
    end
    content << "    ]\n\n    TABLES = Ractor.make_shareable({\n"
    versions.each { |version, keywords| content << "      #{version.dump} => tables[#{unique.index(keywords)}],\n" }
    content << "    })\n  end\nend\n"
    File.write(File.join(root, "lib/syntrix/keywords.rb"), content)
  end
end

KeywordBuilder.write(File.expand_path("..", __dir__)) if $PROGRAM_NAME == __FILE__
