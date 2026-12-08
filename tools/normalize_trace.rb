# frozen_string_literal: true

module OracleTrace
  RANGE = /\d+\.\d+-\d+\.\d+/
  SHIFT = /\AShifting token (.+?) \((#{RANGE})(?=[:) ])/
  LOOKAHEAD = /\ANext token is token (.+?) \((#{RANGE})(?=[:) ])/
  REDUCTION = /\A-> \$\$ = nterm (\S+) \((#{RANGE})(?=[:) ])/

  def self.normalize(trace)
    events = []
    reduction_line = nil
    lookahead = nil

    trace.each_line(chomp: true) do |line|
      case line
      when SHIFT
        if $1 == "error"
          events << ["error", *(lookahead || ['"end-of-input"'])].join("\t")
          break
        end
        events << ["shift", $1, $2].join("\t")
        lookahead = nil
      when LOOKAHEAD
        lookahead = [$1, $2]
      when "Now at end of input."
        lookahead = ['"end-of-input"']
      when /\AReducing stack by rule \d+ \(line (\d+)\):/
        reduction_line = $1
      when REDUCTION
        name, range = $1, $2
        name = name.sub(/\A(\$?@)\d+\z/, '\1')
        events << ["reduce", name, range, "parse.y:#{reduction_line}"].join("\t") if reduction_line
        reduction_line = nil
      when /\Alex_state: (\S+) -> (\S+) at line (\d+)/
        from, to, number = $1, $2, $3
        events << ["state", from.gsub("EXPR_", ""), to.gsub("EXPR_", ""), "parse.y:#{number}"].join("\t")
      when /\A(cond|cmdarg)_stack\((\w+)\): (\d+) at line (\d+)/
        events << [$1, $2, $3, "parse.y:#{$4}"].join("\t")
      when /\Avtable_add:\d+: .*?, (\S+)\z/
        events << ["local", $1].join("\t")
      when /\AError: /
        events << ["error", *(lookahead || [line])].join("\t")
        break
      end
    end

    events
  end
end

puts OracleTrace.normalize($stdin) if $PROGRAM_NAME == __FILE__
