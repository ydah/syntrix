# Syntrix

Check whether Ruby source parses on older Ruby versions. Syntrix returns a verdict and byte ranges for diagnostics. It runs on Ruby 3.3 or newer and has no runtime gem dependencies.

## Install from a checkout

Build and install version 0.2.0 from this repository.

```sh
gem build syntrix.gemspec
gem install --local syntrix-0.2.0.gem
```

Syntrix checks files offline. To use a local checkout from an application's Gemfile, add `gem "syntrix", path: "../syntrix"`.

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
| 3.3 | 3.3.14 |
| 3.4 | 3.4.13 |
| 4.0 | 4.0.10 |
| 4.1 | 4.1.0-preview2 |

Use a series or the exact bundled version. Beginning with Ruby 3.3, any patch version in a supported series uses that series' bundled grammar. The 4.1 target uses the preview grammar listed above. Other targets raise `Syntrix::UnsupportedVersion`.

Syntrix uses a pure Ruby lexer and a deterministic LALR parser. Each target's tables come from CRuby's `parse.y`. For Ruby 3.4 and later, diagnostics follow `parse.y`, which can differ from the default interpreter parser. [Parser comparison](docs/oracle-baseline.md#syntrix-comparison)

Syntrix checks whether source can compile. Version-specific regular expression behavior, general runtime compatibility, CRuby warning parity, AST output, and code rewriting are outside its scope.

## Development

Run `bundle install` on Ruby 3.4 or later. Run `bundle exec rake` for the tests and `bundle exec rake tables:verify` to regenerate the tables in a temporary directory and compare them byte for byte.

`bundle exec rake corpus:build` downloads pinned CRuby and flexr sources. It builds a corpus of syntax examples, standard libraries and default gem sources, seeded mutations, and standalone flexr outputs. CI compares the verdicts with CRuby. Run `bundle exec rake bench` after building the corpus to measure parser and table load times.

Use `tools/trace_diff.rb VERSION FILE` to compare a source file with its saved CRuby trace. [Corpus and comparison commands](docs/oracle-baseline.md)

## License

Syntrix uses the MIT license. The bundled grammar tables derive from [CRuby's tagged source](https://github.com/ruby/ruby/tags). The [table manifest](data/tables/manifest.json) records each tag, commit, and checksum. CRuby's [COPYING](data/tables/COPYING) and [BSDL](data/tables/BSDL) accompany the tables. The benchmark copy of `optparse.rb` comes from CRuby tag `v3_3_0`.

The lexer and parser actions follow CRuby's `parse.y` (Copyright 1993–2007 Yukihiro Matsumoto). The compile checks follow CRuby's `compile.c` (Copyright 2004–2007 Koichi Sasada). CRuby's licensing terms apply to the portions derived from these files.
