# Changelog

## 0.2.0 (unreleased)

- Remove the Prism gem dependency. Check every target with the pure Ruby lexer and CRuby `parse.y` tables.
- Follow `parse.y` for Ruby 3.4 and later, including cases where the interpreter's default parser disagrees.
- Bundle the Ruby 4.1.0-preview2 grammar for the 4.1 target.

## 0.1.0 (unreleased)

- Initial release.
