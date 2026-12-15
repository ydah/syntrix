---
layout: default
title: Reference manual
toc: true
---

# Reference manual

Syntrix checks whether Ruby source parses on a given Ruby version. It reports a verdict and diagnostics with byte ranges. It does not run the code, and the Ruby version you check against does not need to be installed.

- [Getting started](getting-started/) installs Syntrix and checks a first file.
- [Command line](command-line/) describes the `syntrix` command, its output, and its exit statuses.
- [Ruby API](ruby-api/) describes `Syntrix.check`, `Syntrix.parse`, `Syntrix.minimum_version`, and the result objects.
- [Diagnostics](diagnostics/) lists the diagnostic codes and the version features Syntrix explains.
- [Supported targets](targets/) lists the Ruby versions, how Syntrix models them, and what it does not check.

## How it works

Syntrix has a pure Ruby lexer and a deterministic LALR parser. For each target it loads parser tables built from the `parse.y` of a tagged CRuby release, and its lexer and parser actions follow that version's `parse.y`. After parsing, it runs the checks that CRuby's `compile.c` makes before running code, such as invalid `return` or `yield` and void values.

CI compares Syntrix's verdicts with the real CRuby interpreter of every target on a corpus of standard libraries, gems, and mutated sources.
