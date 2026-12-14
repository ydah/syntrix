---
layout: default
title: Diagnostics
toc: true
---

# Diagnostics

Each diagnostic has a code, a severity, a message, and a byte range. Errors make the verdict `:invalid` or `:inconclusive`. Warnings never change the verdict.

## Codes

| Code | Severity | Meaning | Example message |
| --- | --- | --- | --- |
| `SX-E001` | error | The grammar of the target rejects a token. `expected` lists what it accepts there. | `Unexpected "end-of-input" in Ruby 3.4.13` |
| `SX-E002` | error | The lexer rejects the source, such as an invalid escape or encoding. | `invalid Unicode codepoint (too large)` |
| `SX-E003` | error | The target rejects syntax that a later Ruby added. `feature` and `since` name it. | `Ruby 3.0 does not accept anonymous block parameter (&). It was added in Ruby 3.1.` |
| `SX-E004` | error | The source parses but CRuby would refuse to compile it. | `Invalid return in class/module body`, `void value expression` |
| `SX-E900` | error | Syntrix could not decide, so the verdict is `:inconclusive`. | |
| `SX-W001` | warning | The target accepts the syntax but reads it differently from later Rubies. | `Ruby 3.3 interprets the implicit it block parameter differently. Its current behavior began in Ruby 3.4.` |

`SX-E002` and `SX-E004` messages are CRuby's own, so they read like the interpreter's syntax errors.

## Version features

When the target rejects source that a later Ruby accepts, Syntrix looks for the syntax that caused it and reports `SX-E003` instead of a bare `SX-E001` or `SX-E004`. The diagnostic's `feature` is one of the following, and `since` is the series that added it.

| Feature | Since | Syntax |
| --- | --- | --- |
| `conditional_exit_value` | 2.6 | Control-flow exit in a conditional value |
| `endless_range` | 2.6 | Endless range |
| `pattern_matching` | 2.7 | Pattern matching |
| `hash_pattern` | 2.7 | Hash pattern |
| `comment_in_method_chain` | 2.7 | Comment between chained calls |
| `beginless_range` | 2.7 | Beginless range |
| `forwarding_arguments` | 2.7 | Argument forwarding (...) |
| `leading_forwarding_arguments` | 2.7 | Argument forwarding with leading parameters |
| `no_keywords_parameter` | 2.7 | The `**nil` parameter |
| `missing_branch_exit_value` | 2.7 | Control-flow exit in a conditional value without else |
| `endless_method` | 3.0 | Endless method definition |
| `find_pattern` | 3.0 | Find pattern |
| `rightward_assignment` | 3.0 | Rightward assignment |
| `endless_command` | 3.1 | Command call in an endless method definition |
| `anonymous_block_parameter` | 3.1 | Anonymous block parameter (&) |
| `implicit_hash_value` | 3.1 | Omitted hash or keyword value |
| `pin_expression` | 3.1 | Pinned expression |
| `anonymous_keyword_forwarding` | 3.2 | Anonymous keyword argument forwarding (**) |
| `anonymous_rest_forwarding` | 3.2 | Anonymous rest argument forwarding (*) |
| `leading_logical_operator` | 4.0 | Logical operator at the start of a line |

### Warnings

These features are valid on older targets but behave differently there. Syntrix reports `SX-W001` for them on a valid result.

| Feature | Since | Syntax |
| --- | --- | --- |
| `multi_assignment_rescue` | 2.7 | Rescue binding inside multiple assignment |
| `numbered_parameters` | 2.7 | Numbered block parameters |
| `match_predicate` | 3.0 | Boolean result from one-line pattern matching |
| `implicit_it` | 3.4 | The implicit `it` block parameter |
