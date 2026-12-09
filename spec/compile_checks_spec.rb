# frozen_string_literal: true

require "syntrix"
require "syntrix/compile_checks"

RSpec.describe Syntrix::CompileChecks do
  it "leaves a Ruby 4.1 singleton class before leaving its enclosing method" do
    source = "def f; class << self; end; end; module M; end"

    expect(Syntrix.check(source, ruby: "4.1")).to be_valid
  end

  it "uses parse.y's retry messages in Ruby 3.3 and later" do
    {
      "retry" => "Invalid retry without rescue",
      "begin; 1; rescue; else; retry; end" => "Invalid retry after else",
      "begin; 1; ensure; retry; end" => "Invalid retry after ensure",
      "begin; 1; rescue; -> { retry }; end" => "Invalid retry"
    }.each do |source, message|
      expect(Syntrix.check(source, ruby: "3.3").diagnostics.first.message).to eq(message)
    end
  end

  it "evaluates only the explicit receiver of defined? through Ruby 3.4" do
    source = "defined?((begin; break; Object; end).to_s)"

    expect(Syntrix::NativeBackend.check(source, "3.4.13").diagnostics.map(&:message)).to eq(["Invalid break"])
    expect(Syntrix::NativeBackend.check(source, "4.0.10")).to be_valid
    expect(Syntrix::NativeBackend.check("defined?(Object.to_s(begin; break; Object; end))", "3.4.13")).to be_valid
  end

  def node(kind, *children, value: nil, location: nil)
    Syntrix::Actions::Node.new(kind, value, children, location)
  end

  def check(root, version = "3.2.11")
    described_class.check(root, Syntrix::VersionProfile.new(version))
  end

  it "reports the first invalid exit at its location" do
    location = Syntrix::Source.new("break\nnext").location(0, 5)
    root = node(:sequence, node(:break, location: location), node(:next))

    expect(check(root)).to have_attributes(message: "Invalid break", location: location)
  end

  %i[break next redo].each do |kind|
    it "allows #{kind} in loops and blocks, including through class scopes" do
      expect(check(node(:loop, node(:class, node(:rescue, node(kind)))))).to be_nil
      expect(check(node(:block, node(:ensure, node(kind))))).to be_nil
      expect(check(node(:loop, node(:method, node(kind)))).message).to eq("Invalid #{kind}")
    end
  end

  it "keeps retry inside the rescue instruction sequence" do
    expect(check(node(:rescue, node(:loop, node(:retry))))).to be_nil

    %i[block ensure method class module singleton_class].each do |scope|
      expect(check(node(:rescue, node(scope, node(:retry)))).message).to eq("Invalid retry")
    end
  end

  it "allows yield in a method's nested blocks, rescue clauses and ensure clauses" do
    root = node(:method, node(:block, node(:rescue, node(:ensure, node(:yield)))))

    expect(check(root)).to be_nil
    expect(check(node(:method, node(:singleton_class, node(:yield)))).message).to eq("Invalid yield")
    expect(check(node(:block, node(:yield))).message).to eq("Invalid yield")
  end

  it "uses each older version's yield scope" do
    expect(check(node(:class, node(:yield)), "2.7.8")).to be_nil
    expect(check(node(:block, node(:yield)), "2.6.10")).to be_nil
    expect(check(node(:rescue, node(:yield)), "2.5.9")).to be_nil
    expect(check(node(:ensure, node(:yield)), "2.5.9").message).to eq("Invalid yield")
    expect(check(node(:block, node(:yield)), "2.7.8").message).to eq("Invalid yield")
    expect(check(node(:class, node(:yield)), "3.0.7").message).to eq("Invalid yield")
  end

  it "forbids named bindings inside pattern alternatives" do
    left = node(:pattern_binding, value: "_first")
    right = node(:pattern_binding, value: "second")

    expect(check(node(:pattern_alternative, left, right)).message).to eq("illegal variable in alternative pattern (second)")
    expect(check(node(:pattern_alternative, left))).to be_nil
    expect(check(node(:sequence, node(:pattern_alternative, left), right))).to be_nil
  end

  it "limits the keyword parameter count starting in Ruby 3.4" do
    root = node(:keyword_parameters, value: 65_536)

    expect(check(root, "3.3.14")).to be_nil
    expect(check(root, "3.4.13").message).to eq("too many keyword parameters (65536, maximum is 65535)")
    expect(check(node(:keyword_parameters, value: 65_535), "4.0.10")).to be_nil
  end

  it "counts unique call keyword names when the candidate count exceeds the limit" do
    associations = Array.new(65_536) { |index| node(:association, value: "a#{index}") }
    root = node(:keyword_arguments, node(:associations, *associations, value: associations.length), value: associations.length)

    expect(check(root, "3.4.13").message).to eq("too many keyword arguments (65536, maximum is 65535)")
    associations[-1] = associations.first
    root = node(:keyword_arguments, node(:associations, *associations, value: associations.length), value: associations.length)
    expect(check(root, "4.0.10")).to be_nil
  end

  describe "native source checks" do
    {
      "while true; class C; break; end; end" => nil,
      "while true; def f; next; end; end" => "Invalid next",
      "redo while true" => nil,
      "for x in []; next; end" => nil,
      "for x in (begin; break; []; end); end" => "Invalid break",
      "begin; retry; rescue; end" => "Invalid retry",
      "begin; 1; rescue; retry; end" => nil,
      "begin; 1; rescue; -> { retry }; end" => "Invalid retry",
      "begin; 1; rescue; begin; 1; ensure; retry; end; end" => "Invalid retry",
      "begin; break; rescue; next; end" => "Invalid next",
      "begin; break; rescue; next; ensure; redo; end" => "Invalid redo",
      "raise rescue retry" => nil,
      "defined?(break)" => nil,
      "defined?(yield)" => nil,
      "while true; BEGIN { break }; end" => "BEGIN is permitted only at toplevel",
      "def f; -> { yield }; end" => nil,
      "def f; class << self; yield; end; end" => "Invalid yield",
      "def f; class << (begin; yield; self; end); end; end" => nil,
      "END { next }" => nil,
      "case x; in [a] | [b]; end" => "illegal variable in alternative pattern (a)",
      "case x; in [1] | [2] => a; end" => nil
    }.each do |source, message|
      it "checks #{source.inspect}" do
        result = Syntrix::NativeBackend.check(source, "3.2.11")

        if message
          expect(result.verdict).to eq(:invalid)
          expect(result.diagnostics.first.message).to eq(message)
        else
          expect(result.verdict).to eq(:valid)
        end
      end
    end
  end

  it "checks quoted implicit bindings in a Ruby 3.4 pattern alternative" do
    result = Syntrix::NativeBackend.check("case x; in {'a':} | {b:}; end", "3.4.13")

    expect(result.diagnostics.first.message).to eq("illegal variable in alternative pattern (a)")
  end

  it "reports Ruby 4.0's more specific pattern-alternative diagnostics" do
    right = Syntrix::NativeBackend.check("case x; in [1] | [b]; end", "4.0.10")
    left = Syntrix::NativeBackend.check("case x; in [a] | [2]; end", "4.0.10")
    duplicate = Syntrix::NativeBackend.check("case x; in [a] | [a]; end", "4.0.10")
    earlier = Syntrix::NativeBackend.check("case x; in [a, (1 | 2)]; end", "4.0.10")

    expect(right.diagnostics.first.message).to eq("variable capture in alternative pattern")
    expect(left.diagnostics.first.message).to eq("alternative pattern after variable capture")
    expect(duplicate.diagnostics.first.message).to eq("duplicated variable name")
    expect(earlier.diagnostics.first.message).to eq("alternative pattern after variable capture")
  end

  it "uses the alternatives' own captures in Ruby 4.1 patterns" do
    expect(Syntrix.check("x in [a, (1 | 2)]", ruby: "4.1")).to be_valid
    expect(Syntrix.check("x in [1] | [a]", ruby: "4.1").diagnostics.first&.message)
      .to eq("variable capture in alternative pattern")
    expect(Syntrix.check("x in [a] | [1]", ruby: "4.1").diagnostics.first&.message)
      .to eq("alternative pattern after variable capture")
  end

  it "keeps return in a singleton class nested in a method on Ruby 3.4" do
    source = "def f; class << self; return; end; end"

    expect(Syntrix::NativeBackend.check(source, "3.4.13")).to be_valid
    expect(Syntrix::NativeBackend.check("class << self; return; end", "3.4.13")).not_to be_valid
  end
end
