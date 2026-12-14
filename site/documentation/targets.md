---
layout: default
title: Supported targets
toc: true
---

# Supported targets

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

## Choosing a target

Pass a series, such as `3.2`, or the exact bundled version, such as `3.2.11`. From Ruby 3.3, any patch version in a supported series also selects that series' grammar, so `3.4.1` checks with 3.4.13. Any other value raises `Syntrix::UnsupportedVersion`.

The 4.1 target uses the preview grammar listed above and can change before Ruby 4.1 is released.

## Ruby 3.4 and later

Ruby 3.4 made Prism the default parser, while `parse.y` remains available with `--parser=parse.y`. Syntrix follows `parse.y` for every target, so for Ruby 3.4 and later its results can differ from the interpreter's default parser where the two disagree.

## What Syntrix checks

- The grammar and lexer of the target, including its keywords, literals, escapes, heredocs, and encodings.
- The checks CRuby makes before running code, such as duplicated arguments, invalid `return`, `yield`, `break`, and `next`, void values, numbered parameter conflicts, and regular expressions with invalid syntax or unknown Unicode properties.

## What it does not check

- Runtime behavior, such as methods and constants that a version lacks.
- Regular expression behavior beyond whether a literal compiles.
- CRuby's warnings, apart from the version features listed in [Diagnostics](../diagnostics/).
- An AST, formatting, or code rewriting.
