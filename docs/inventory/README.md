# CRuby parser inventories

`actions-<version>.tsv` lists grammar actions in Lrama rule order. Its columns are the normalized rule signature, the `parse.y` line, the comma-separated action tags, and the first line of the action body.

`errors-<version>.tsv` lists the source file, line, call name, and C string expression for direct parser and compiler error calls. Adjacent literals and `PRI` format macros stay together. Repeated messages retain their separate call sites.

After updating a tagged grammar, regenerate the inventories and keyword tables:

```sh
bundle exec ruby tools/inventory_actions.rb 3.2.11
bundle exec ruby tools/inventory_errors.rb 3.2.11
bundle exec ruby tools/build_keywords.rb
```
