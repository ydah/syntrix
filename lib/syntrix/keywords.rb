# frozen_string_literal: true

# Generated from CRuby's defs/keywords by tools/build_keywords.rb.
module Syntrix
  module Keywords
    tables = [
      {
        "__ENCODING__" => ["keyword__ENCODING__", "keyword__ENCODING__", 2],
        "__LINE__" => ["keyword__LINE__", "keyword__LINE__", 2],
        "__FILE__" => ["keyword__FILE__", "keyword__FILE__", 2],
        "BEGIN" => ["keyword_BEGIN", "keyword_BEGIN", 2],
        "END" => ["keyword_END", "keyword_END", 2],
        "alias" => ["keyword_alias", "keyword_alias", 4224],
        "and" => ["keyword_and", "keyword_and", 1],
        "begin" => ["keyword_begin", "keyword_begin", 1],
        "break" => ["keyword_break", "keyword_break", 64],
        "case" => ["keyword_case", "keyword_case", 1],
        "class" => ["keyword_class", "keyword_class", 512],
        "def" => ["keyword_def", "keyword_def", 128],
        "defined?" => ["keyword_defined", "keyword_defined", 16],
        "do" => ["keyword_do", "keyword_do", 1],
        "else" => ["keyword_else", "keyword_else", 1],
        "elsif" => ["keyword_elsif", "keyword_elsif", 1],
        "end" => ["keyword_end", "keyword_end", 2],
        "ensure" => ["keyword_ensure", "keyword_ensure", 1],
        "false" => ["keyword_false", "keyword_false", 2],
        "for" => ["keyword_for", "keyword_for", 1],
        "if" => ["keyword_if", "modifier_if", 1],
        "in" => ["keyword_in", "keyword_in", 1],
        "module" => ["keyword_module", "keyword_module", 1],
        "next" => ["keyword_next", "keyword_next", 64],
        "nil" => ["keyword_nil", "keyword_nil", 2],
        "not" => ["keyword_not", "keyword_not", 16],
        "or" => ["keyword_or", "keyword_or", 1],
        "redo" => ["keyword_redo", "keyword_redo", 2],
        "rescue" => ["keyword_rescue", "modifier_rescue", 64],
        "retry" => ["keyword_retry", "keyword_retry", 2],
        "return" => ["keyword_return", "keyword_return", 64],
        "self" => ["keyword_self", "keyword_self", 2],
        "super" => ["keyword_super", "keyword_super", 16],
        "then" => ["keyword_then", "keyword_then", 1],
        "true" => ["keyword_true", "keyword_true", 2],
        "undef" => ["keyword_undef", "keyword_undef", 4224],
        "unless" => ["keyword_unless", "modifier_unless", 1],
        "until" => ["keyword_until", "modifier_until", 1],
        "when" => ["keyword_when", "keyword_when", 1],
        "while" => ["keyword_while", "modifier_while", 1],
        "yield" => ["keyword_yield", "keyword_yield", 16],
      },
    ]

    TABLES = Ractor.make_shareable({
      "2.5.9" => tables[0],
      "2.6.10" => tables[0],
      "2.7.8" => tables[0],
      "3.0.7" => tables[0],
      "3.1.7" => tables[0],
      "3.2.11" => tables[0],
      "3.3.14" => tables[0],
      "3.4.13" => tables[0],
      "4.0.10" => tables[0],
      "4.1.0-preview2" => tables[0],
    })
  end
end
