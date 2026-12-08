# Syntrix

Check whether Ruby source parses on older Ruby versions. Syntrix returns a verdict and byte ranges for diagnostics. It runs on Ruby 3.3 or newer.

## Install from a checkout

Version 0.1.0 is unreleased. Build and install the gem from this repository:

```sh
gem build syntrix.gemspec
gem install --local syntrix-0.1.0.gem
```

For local installation, install `prism` first if it is missing. Syntrix can then check files offline. To use a local checkout from an application's Gemfile, add `gem "syntrix", path: "../syntrix"`.

## Check a file

```sh
syntrix check --ruby 2.5 lexer.rb
syntrix check --ruby 3.0 --format json lexer.rb
syntrix minimum-version lexer.rb
syntrix versions
```

Both file commands accept multiple paths. `check` exits with 0 if all files are valid, 1 if any file is invalid, or 2 if any check is inconclusive. A usage error exits with 64. JSON output is an array with one result per file. Each diagnostic range is a two-element array with the inclusive start and exclusive end byte offsets.

## Check a string

```ruby
require "syntrix"

source = "def forward(&)\n  listen(&)\nend"
result = Syntrix.check(source, ruby: "3.0", path: "lexer.rb")
result.verdict                           # => :invalid
diagnostic = result.diagnostics.first
diagnostic.feature                       # => :anonymous_block_parameter
source.byteslice(diagnostic.range)       # => "&"
Syntrix.minimum_version(source)          # => "3.1"
```

`Syntrix.check` returns an immutable result with `valid?`, `verdict`, and `diagnostics`. Diagnostic lines start at 1. Columns and byte offsets start at 0. Grammar diagnostics expose terminal identifiers in `expected` and their display names in `expected_names`. Warning diagnostics can accompany a valid result. `minimum_version` returns `nil` if no supported target accepts the source.

## Supported targets

| Series | Bundled grammar |
| --- | --- |
| 2.5 | 2.5.9 |
| 2.6 | 2.6.10 |
| 2.7 | 2.7.8 |
| 3.0 | 3.0.7 |
| 3.1 | 3.1.7 |
| 3.2 | 3.2.11 |

Use the series or the exact bundled patch version for a legacy target. Beginning with Ruby 3.3, supported series depend on the installed Prism release. Run `syntrix versions` or call `Syntrix.supported_versions` for the list. Other targets raise `Syntrix::UnsupportedVersion`.

For legacy targets, Syntrix lexes source with Prism's Ruby 3.3 grammar and feeds the tokens to a recognizer built from the target CRuby release's `parse.y`. Prism diagnostics and version rules cover checks outside the grammar tables. For Ruby 3.3 and newer, Prism checks the requested version directly.

```mermaid
flowchart LR
  Source --> Prism
  Prism -->|Legacy tokens| Bridge[Token bridge]
  Bridge --> LALR[Bundled CRuby grammar]
  Prism -->|Syntax diagnostics and AST| Rules[Version rules]
  LALR --> Result
  Rules --> Result
```

Syntrix checks whether source can compile. Version-specific regular expression behavior, general runtime compatibility, CRuby warning parity, AST output, and code rewriting are outside its scope.

## Development

Run `bundle install` on Ruby 3.4 or later. Run `bundle exec rake` for the tests and `bundle exec rake tables:verify` to regenerate the tables in a temporary directory and compare them byte for byte.

`bundle exec rake corpus:build` downloads pinned CRuby and flexr sources. It builds a corpus of syntax examples, standard libraries and default gem sources, seeded mutations, and standalone flexr outputs. CI compiles that corpus with each legacy CRuby release and compares the verdicts. Run `bundle exec rake bench` after building the corpus to measure recognition and table load times.

Use `SYNTRIX_ENGINE=native` to test the experimental pure Ruby parser. Use `tools/trace_diff.rb VERSION FILE` to compare one source file with its saved CRuby trace. [Corpus and comparison commands](docs/oracle-baseline.md)

## License

Syntrix uses the MIT license. The bundled grammar tables derive from [CRuby's tagged source](https://github.com/ruby/ruby/tags). The [table manifest](data/tables/manifest.json) records each tag, commit, and checksum. CRuby's [COPYING](data/tables/COPYING) and [BSDL](data/tables/BSDL) accompany the tables. The benchmark copy of `optparse.rb` comes from CRuby tag `v3_3_0`.

The experimental lexer and parser actions follow CRuby's `parse.y` (Copyright 1993–2007 Yukihiro Matsumoto). The compile checks follow CRuby's `compile.c` (Copyright 2004–2007 Koichi Sasada). CRuby's licensing terms apply to the portions derived from these files.
