---
layout: default
title: Ruby API
toc: true
---

# Ruby API

```ruby
require "syntrix"
```

## `Syntrix.check(source, ruby:, path: "(source)")`

Checks `source` against the target `ruby` and returns a `Syntrix::Result`. `ruby` takes a series such as `"3.0"` or an exact bundled version such as `"3.0.7"`. `path` appears in messages that point at another line, such as numbered parameter errors.

```ruby
source = "def forward(&)\n  listen(&)\nend"
result = Syntrix.check(source, ruby: "3.0", path: "lexer.rb")
result.verdict                      # => :invalid
diagnostic = result.diagnostics.first
diagnostic.code                     # => "SX-E003"
diagnostic.feature                  # => :anonymous_block_parameter
diagnostic.since                    # => "3.1"
source.byteslice(diagnostic.range)  # => "&"
```

Syntrix reads `source` as bytes in its magic comment encoding, or UTF-8 without one. Pass the file contents as read with `File.binread` to keep invalid bytes as they are.

An unsupported `ruby` raises `Syntrix::UnsupportedVersion`, a subclass of `ArgumentError`.

## `Syntrix.parse(source, ruby:, path: "(source)")`

Use `parse` when you need source locations as well as syntax diagnostics.
The returned `Syntrix::ParseResult` has the same `verdict`, `valid?`, and
`diagnostics` as `check`. It also has two frozen arrays, `tokens` and
`declarations`. Both arrays are empty when the verdict is invalid or
inconclusive.

```ruby
result = Syntrix.parse("module M; class C; end; end", ruby: "3.4")
result.tokens.first.symbol                     # => "keyword_module"
result.declarations.map(&:kind)                # => [:module, :class]
result.declarations.last.location.slice        # => "class C; end"
```

- Each token has a `symbol` (the target grammar's terminal name as a string)
  and a `location`. Tokens follow parser read order. They omit comments and
  some whitespace. Heredoc tokens can share the opener's location or appear
  out of source order. For a valid input, the last token is `END_OF_INPUT`.
  Its start offset marks the end of the code, including the case where
  an `__END__` line starts a data section.
- Each declaration has a `kind` (`:class`, `:singleton_class`, or `:module`)
  and a `location` from the opening keyword through the closing `end`.
  Declarations are ordered by starting byte offset, including nested ones.
- A location provides `start_offset` and `end_offset` (zero-based byte
  offsets, end exclusive), `start_line` (one-based), and `slice` (the
  original bytes as a binary string).

## `Syntrix.minimum_version(source)`

Returns the oldest supported series that accepts `source`, or `nil` if none does.

```ruby
Syntrix.minimum_version("def forward(&) = listen(&)")  # => "3.1"
Syntrix.minimum_version("def f(")                      # => nil
```

## `Syntrix.supported_versions`

Returns the supported series as an array of strings, from `"2.5"` to `"4.1"`.

## `Syntrix::Result`

An immutable value.

| Method | Returns |
| --- | --- |
| `verdict` | `:valid`, `:invalid`, or `:inconclusive` |
| `valid?` | `true` if the verdict is `:valid` |
| `diagnostics` | A frozen array of `Syntrix::Diagnostic`, errors first |

A valid result can carry warning diagnostics.

## `Syntrix::Diagnostic`

An immutable value. `to_h` returns its fields as a hash.

| Field | Description |
| --- | --- |
| `code` | Diagnostic code, such as `"SX-E001"`. See [Diagnostics](../diagnostics/). |
| `severity` | `:error` or `:warning` |
| `message` | Human-readable message |
| `range` | Byte range in the source, end exclusive |
| `line` | Line number, starting at 1 |
| `column` | Byte column, starting at 0 |
| `expected` | Terminal identifiers the grammar expected at the error |
| `expected_names` | Display names of the expected terminals |
| `feature` | The version feature the diagnostic explains, or `nil` |
| `since` | The series that added `feature`, or `nil` |

## Ractors

`Syntrix::Result` and diagnostics are shareable, and `Syntrix.check` can run inside a Ractor.

```ruby
actor = Ractor.new(source) { |text| Syntrix.check(text, ruby: "3.2") }
```
