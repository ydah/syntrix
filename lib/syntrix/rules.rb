# frozen_string_literal: true

module Syntrix
  module Rules
    Rule = Data.define(:feature, :since, :summary, :severity, :matches)
    Hit = Data.define(:rule, :location)
    DEFINITIONS = []

    def self.define(feature, since, summary, severity: :error, **matches)
      DEFINITIONS << Rule.new(feature, since, summary, severity, matches)
    end

    def self.explanation(hits, rejected)
      return unless rejected

      hits.select do |hit|
        location = hit.location
        hit.rule.severity == :error && location.start_offset <= rejected.start_offset &&
          (rejected.start_offset <= location.end_offset ||
            location.end_offset == rejected.start_offset - 1 && location.end_line == rejected.start_line)
      end.min_by { |hit| [(rejected.start_offset - hit.location.end_offset).clamp(0, Float::INFINITY), hit.location.length] }
    end

    def self.find(root, version, warnings_only: false)
      active = BY_NODE.fetch(warnings_only).fetch(version)
      return [] if active.empty?

      hits = []
      pending = [[root, nil]]
      until pending.empty?
        node, block = pending.pop
        type = node.type
        case type
        when :block_node, :lambda_node then block = node
        when :def_node, :class_node, :module_node, :singleton_class_node then block = nil
        end

        active[type]&.each do |rule|
          match = rule.matches.fetch(type)
          location = match ? match.call(node, block) : node.location
          hits << Hit.new(rule, location) if location
        end

        node.compact_child_nodes.reverse_each { |child| pending << [child, block] }
      end
      hits
    end

    Dir[File.join(__dir__, "rules/*.rb")].sort.each { |path| require path }

    BY_NODE = [true, false].to_h do |warnings_only|
      [warnings_only, Targets::VERSIONS.to_h do |version|
        by_node = {}
        DEFINITIONS.each do |rule|
          next unless version < rule.since && (!warnings_only || rule.severity == :warning)

          rule.matches.each_key { |type| (by_node[type] ||= []) << rule }
        end
        [version, by_node]
      end]
    end
    Ractor.make_shareable(BY_NODE)
  end
end
