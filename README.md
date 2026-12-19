<p align="center">
  <img src="site/assets/images/logo.svg" alt="" width="120" height="120">
</p>

<h1 align="center">Syntrix</h1>

<p align="center">
  <a href="https://rubygems.org/gems/syntrix"><img src="https://img.shields.io/gem/v/syntrix?style=flat-square&amp;label=gem&amp;color=319e8c&amp;logo=rubygems&amp;logoColor=white" alt="RubyGems version"></a>
  <a href="https://rubygems.org/gems/syntrix"><img src="https://img.shields.io/gem/dt/syntrix?style=flat-square&amp;label=downloads&amp;color=4d69af" alt="Total RubyGems downloads"></a>
  <a href="syntrix.gemspec"><img src="https://img.shields.io/badge/Ruby-3.3%2B-cc342d?style=flat-square&amp;logo=ruby&amp;logoColor=white" alt="Ruby &gt;= 3.3"></a>
  <a href="https://github.com/ydah/syntrix/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/ydah/syntrix/ci.yml?style=flat-square&amp;branch=main&amp;label=CI" alt="CI status"></a>
  <a href="LICENSE.txt"><img src="https://img.shields.io/badge/license-MIT-356aa0?style=flat-square" alt="MIT license"></a>
</p>

<p align="center">
  <a href="https://github.com/ydah/syntrix/actions/workflows/codeql.yml"><img src="https://img.shields.io/github/actions/workflow/status/ydah/syntrix/codeql.yml?style=flat-square&amp;branch=main&amp;label=CodeQL" alt="CodeQL status"></a>
  <a href="https://github.com/ydah/syntrix/actions/workflows/zizmor.yml"><img src="https://img.shields.io/github/actions/workflow/status/ydah/syntrix/zizmor.yml?style=flat-square&amp;branch=main&amp;label=zizmor" alt="zizmor status"></a>
  <a href="https://ydah.github.io/syntrix/"><img src="https://img.shields.io/badge/website-project-317a66?style=flat-square" alt="Website"></a>
  <a href="CHANGELOG.md"><img src="https://img.shields.io/badge/changelog-history-626b80?style=flat-square" alt="Changelog"></a>
  <a href="https://github.com/ydah/syntrix/issues"><img src="https://img.shields.io/github/issues/ydah/syntrix?style=flat-square&amp;label=issues" alt="Open issues"></a>
</p>

<p align="center">
  Check whether Ruby source parses on older Ruby versions.<br>
  <a href="https://ydah.github.io/syntrix/">Reference manual</a> ·
  <a href="https://ydah.github.io/syntrix/documentation/getting-started/">Getting started</a> ·
  <a href="CHANGELOG.md">Changelog</a>
</p>

Syntrix checks Ruby source against any series from Ruby 2.5 to 4.1 and returns a verdict with diagnostics. It uses a pure Ruby lexer and parser tables built from each CRuby release's `parse.y`, so the target Ruby does not need to be installed. It runs on Ruby 3.3 or newer and has no runtime gem dependencies.

## Installation

```sh
gem install syntrix
```

Or add it to an application's Gemfile:

```ruby
gem "syntrix"
```

## Usage

```console
$ syntrix check --ruby 3.0 lexer.rb
lexer.rb: invalid
lexer.rb:1:12: SX-E003 Ruby 3.0 does not accept anonymous block parameter (&). It was added in Ruby 3.1. (expected "local variable or method")

$ syntrix minimum-version lexer.rb
lexer.rb: 3.1
```

```ruby
require "syntrix"

source = "def forward(&)\n  listen(&)\nend"
result = Syntrix.check(source, ruby: "3.0", path: "lexer.rb")
result.verdict                     # => :invalid
result.diagnostics.first.feature   # => :anonymous_block_parameter
Syntrix.minimum_version(source)    # => "3.1"
```

Use `Syntrix.parse(source, ruby: "3.4")` to get parser tokens and class and module locations alongside diagnostics.

The [reference manual](https://ydah.github.io/syntrix/) describes the [command line](https://ydah.github.io/syntrix/documentation/command-line/), the [Ruby API](https://ydah.github.io/syntrix/documentation/ruby-api/), the [diagnostic codes](https://ydah.github.io/syntrix/documentation/diagnostics/), and the [supported targets](https://ydah.github.io/syntrix/documentation/targets/).

## Supported targets

| Series | 2.5 | 2.6 | 2.7 | 3.0 | 3.1 | 3.2 | 3.3 | 3.4 | 4.0 | 4.1 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Grammar | 2.5.9 | 2.6.10 | 2.7.8 | 3.0.7 | 3.1.7 | 3.2.11 | 3.3.14 | 3.4.13 | 4.0.10 | 4.1.0-preview2 |

For Ruby 3.4 and later, Syntrix follows `parse.y`, which can differ from the interpreter's default parser. [Parser comparison](docs/oracle-baseline.md#syntrix-comparison)

Syntrix checks whether source can compile. Runtime compatibility, CRuby warning parity, AST output, and code rewriting are outside its scope.

## Development

Run `bundle install` on Ruby 3.4 or later, then:

| Command | Purpose |
| --- | --- |
| `bundle exec rake` | Run the tests |
| `bundle exec rake tables:verify` | Regenerate the tables in a temporary directory and compare them byte for byte |
| `bundle exec rake corpus:build` | Download pinned CRuby and flexr sources and build the comparison corpus |
| `bundle exec rake bench` | Measure parser and table load times after building the corpus |
| `tools/trace_diff.rb VERSION FILE` | Compare a source file with its saved CRuby trace |

CI compares Syntrix's verdicts with CRuby. See [Corpus and comparison commands](docs/oracle-baseline.md). The reference manual lives in [`site/`](site/) and is published with GitHub Pages.

## License

Syntrix uses the MIT license. The bundled grammar tables derive from [CRuby's tagged source](https://github.com/ruby/ruby/tags). The [table manifest](data/tables/manifest.json) records each tag, commit, and checksum. CRuby's [COPYING](data/tables/COPYING) and [BSDL](data/tables/BSDL) accompany the tables. The benchmark copy of `optparse.rb` comes from CRuby tag `v3_3_0`.

The lexer and parser actions follow CRuby's `parse.y` (Copyright 1993–2007 Yukihiro Matsumoto). The compile checks follow CRuby's `compile.c` (Copyright 2004–2007 Koichi Sasada). CRuby's licensing terms apply to the portions derived from these files.
