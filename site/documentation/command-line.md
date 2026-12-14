---
layout: default
title: Command line
toc: true
---

# Command line

```text
syntrix check --ruby VERSION [--format text|json] FILE...
syntrix minimum-version FILE...
syntrix versions
```

`syntrix --help` prints this usage.

## `syntrix check`

Checks each file against one target version. `--ruby` is required and takes a series such as `3.0` or an exact bundled version such as `3.0.7`. See [Supported targets](../targets/) for the accepted values.

```console
$ syntrix check --ruby 3.3 it.rb
it.rb: valid
it.rb:1:12: SX-W001 Ruby 3.3 interprets the implicit it block parameter differently. Its current behavior began in Ruby 3.4.

$ syntrix check --ruby 3.4 broken.rb
broken.rb: invalid
broken.rb:2:0: SX-E001 Unexpected "end-of-input" in Ruby 3.4.13 (expected ')')
```

The text format prints `PATH: VERDICT` for each file, followed by one line for each diagnostic. A valid file can still have warnings.

### JSON output

`--format json` prints an array with one object per file:

```console
$ syntrix check --ruby 3.0 --format json lexer.rb
```

```json
[
  {
    "path": "lexer.rb",
    "verdict": "invalid",
    "diagnostics": [
      {
        "code": "SX-E003",
        "severity": "error",
        "message": "Ruby 3.0 does not accept anonymous block parameter (&). It was added in Ruby 3.1.",
        "range": [12, 13],
        "line": 1,
        "column": 12,
        "expected": ["tIDENTIFIER"],
        "expected_names": ["\"local variable or method\""],
        "feature": "anonymous_block_parameter",
        "since": "3.1"
      }
    ]
  }
]
```

The command prints the JSON on one line; it is formatted here for reading. `range` holds the inclusive start and exclusive end byte offsets. See [Diagnostics](../diagnostics/) for each field.

## `syntrix minimum-version`

Prints the oldest supported series that accepts each file, or `no supported version`.

```console
$ syntrix minimum-version lexer.rb it.rb
lexer.rb: 3.1
it.rb: 2.5
```

## `syntrix versions`

Prints the supported series, one per line, from `2.5` to `4.1`.

## Exit status

| Status | `check` | `minimum-version` |
| --- | --- | --- |
| 0 | Every file is valid | Every file has a version |
| 1 | A file is invalid | A file has no supported version |
| 2 | A check is inconclusive | |
| 64 | Usage error, unsupported version, or unreadable file | Usage error or unreadable file |

When files have different results, `check` exits with the highest status.
