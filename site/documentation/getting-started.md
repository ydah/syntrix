---
layout: default
title: Getting started
toc: true
---

# Getting started

## Requirements

Syntrix runs on Ruby 3.3 or newer and has no runtime gem dependencies. It checks source for Ruby 2.5 through 4.1 regardless of the Ruby that runs it.

## Install

```console
$ gem install syntrix
```

To use it from an application, add it to the Gemfile:

```ruby
gem "syntrix"
```

## Check a file

Pass the target version with `--ruby` and one or more files:

```console
$ syntrix check --ruby 3.0 lexer.rb
lexer.rb: invalid
lexer.rb:1:12: SX-E003 Ruby 3.0 does not accept anonymous block parameter (&). It was added in Ruby 3.1. (expected "local variable or method")
```

Each diagnostic line shows the path, the line (from 1), the column (from 0), the code, and the message.

## Find the oldest Ruby that accepts a file

```console
$ syntrix minimum-version lexer.rb
lexer.rb: 3.1
```

## Check from Ruby

```ruby
require "syntrix"

result = Syntrix.check(File.read("lexer.rb"), ruby: "3.0", path: "lexer.rb")
result.valid?  # => false
```

See [Command line](../command-line/) and [Ruby API](../ruby-api/) for the details.
