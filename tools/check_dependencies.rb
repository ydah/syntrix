# frozen_string_literal: true

require "bundler"

lock = Bundler::LockfileParser.new(Bundler.read_file(Bundler.default_lockfile))
specs = lock.specs.group_by(&:name)
allowed = %w[syntrix prism json lrama rake rbs rspec]
work = allowed.drop(1)
until work.empty?
  name = work.shift
  specs.fetch(name, []).each do |spec|
    spec.dependencies.each do |dependency|
      next if allowed.include?(dependency.name)

      allowed << dependency.name
      work << dependency.name
    end
  end
end

extras = (specs.keys - allowed) | (specs.keys & %w[parser])
abort "Unexpected gems: #{extras.sort.join(", ")}" unless extras.empty?

runtime = specs.fetch("syntrix").first.dependencies.map(&:name).sort
abort "Expected only the prism runtime dependency, found #{runtime.join(", ")}" unless runtime == %w[prism]

puts "Dependency allowlist verified"
