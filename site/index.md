---
layout: default
hero: true
---

<div class="features">
  <div class="feature">
    <h3>Ten Ruby versions</h3>
    <p>Check source against every series from Ruby 2.5 to 4.1 on a single Ruby 3.3+ process.</p>
  </div>
  <div class="feature">
    <h3>CRuby's own grammar</h3>
    <p>Parser tables come from the <code>parse.y</code> of each tagged CRuby release.</p>
  </div>
  <div class="feature">
    <h3>Explains the version</h3>
    <p>Diagnostics name the syntax that is missing and the Ruby version that added it.</p>
  </div>
  <div class="feature">
    <h3>No dependencies</h3>
    <p>Pure Ruby, offline, and safe to call from a Ractor.</p>
  </div>
</div>

## Check a file

```console
$ syntrix check --ruby 3.0 lexer.rb
lexer.rb: invalid
lexer.rb:1:12: SX-E003 Ruby 3.0 does not accept anonymous block parameter (&). It was added in Ruby 3.1. (expected "local variable or method")

$ syntrix minimum-version lexer.rb
lexer.rb: 3.1
```

## Check a string

```ruby
require "syntrix"

source = "def forward(&)\n  listen(&)\nend"
result = Syntrix.check(source, ruby: "3.0")
result.verdict                     # => :invalid
result.diagnostics.first.feature   # => :anonymous_block_parameter
Syntrix.minimum_version(source)    # => "3.1"
```

Read the [getting started guide]({{ '/documentation/getting-started/' | relative_url }}) or the [reference manual]({{ '/documentation/' | relative_url }}).
