# frozen_string_literal: true

module Syntrix
  class Scope
    def initialize(trace: nil)
      @trace = trace
      @frames = [[{}, true]]
    end

    def push(closed:) = @frames << [{}, closed]
    def pop = @frames.pop

    def define(name)
      @frames.last.first[name] = true
    end

    def declare(name, parameter: false)
      return if !parameter && self.defined?(name)

      define(name)
      @trace << "local\t#{name}" if @trace
    end

    def defined_here?(name) = @frames.last.first.key?(name)

    def defined_in_closed_scope?(name)
      @frames.reverse_each.find(&:last).first.key?(name)
    end

    def defined_in_block?(name)
      @frames.reverse_each.take_while { |_, closed| !closed }.any? { |locals, _| locals.key?(name) }
    end

    def defined?(name)
      @frames.reverse_each do |locals, closed|
        return true if locals.key?(name)
        break if closed
      end
      false
    end
  end
end
