# CRuby oracle baseline

This baseline measures Syntrix before the native parser switch. The Phase 1 candidate `725a837` passed 574 specs under Ruby 3.4.9 with Prism 2.1.0.

## Corpus

The baseline corpus contains 7,480 Ruby files. It uses the six standard-library pins through Ruby 3.2.11 from the original Syntrix history (`73241a42f35cedba1f6f7c236835999239149662`). Those pins are recorded in the current table manifest. [Corpus generator](../tools/build_corpus.rb) · [Standard-library pins](../data/tables/manifest.json)

| Input | Files |
| --- | ---: |
| Matrix fixtures | 77 |
| Ruby 2.5.9 standard library | 583 |
| Ruby 2.6.10 standard library | 787 |
| Ruby 2.7.8 standard library | 863 |
| Ruby 3.0.7 standard library | 743 |
| Ruby 3.1.7 standard library | 748 |
| Ruby 3.2.11 standard library | 800 |
| Ruby 3.4.9 standard library | 869 |
| Mutated Ruby 3.4.9 standard-library files | 2,000 |
| flexr generated lexers | 10 |

The Ruby 3.4.9 pin is `76cca827ab52ab1d346a728f068d5b8da3e2952b`. The mutations use seed 42. The flexr input is commit `30dc6d5a9b3a4e6fe7f7389a90f23f7c8942040e`, with five examples generated for each of Ruby 2.5 and Ruby 3.0.

- SHA-256 of the corpus manifest bytes is `3fd2aafa174a8cd57ed04e10493c3870e4c6fcd485709f9263a5da9ccec51dc4`.
- SHA-256 of the corpus content is `8846927daaeeda31a6158bac6983b6b76f33b7daf8f41b8110e20c4942da5f99`. In manifest order, the hash takes each relative path, a NUL byte, the lowercase hexadecimal SHA-256 of that file, and a newline.

## Oracle results

All nine interpreters were built for Linux arm64 from the CRuby release tarballs. Each interpreter produced a parse.y trace on standard output for `foo = [0]\nfoo [1]\n`, loaded Ripper, and reported `duplicated argument name` when compiling `def f(a, a); end`. On Ruby 3.4.13 and 4.0.10, the Prism parser reported `syntax error found` for the same invalid program. [CRuby release archives](https://cache.ruby-lang.org/pub/ruby/)

Each result file contains one `RubyVM::InstructionSequence.compile_file` verdict per manifest path. On Ruby 3.4 and 4.0, the oracle used `--parser=parse.y` for the main results and `--parser=prism` for the second run.

The Ruby 2.7.8 core install completed with default-gem installation skipped because the build excluded OpenSSL. The core install passed the same oracle checks.

| CRuby | parse.y accepted | parse.y rejected | Prism accepted | Prism rejected |
| --- | ---: | ---: | ---: | ---: |
| 2.5.9 | 6,287 | 1,193 | — | — |
| 2.6.10 | 6,325 | 1,155 | — | — |
| 2.7.8 | 6,343 | 1,137 | — | — |
| 3.0.7 | 6,354 | 1,126 | — | — |
| 3.1.7 | 6,373 | 1,107 | — | — |
| 3.2.11 | 6,376 | 1,104 | — | — |
| 3.3.14 | 6,376 | 1,104 | — | — |
| 3.4.13 | 6,377 | 1,103 | 6,378 | 1,102 |
| 4.0.10 | 6,377 | 1,103 | 6,378 | 1,102 |

The six parse.y result files through Ruby 3.2.11 also matched the verdict and diagnostic TSVs from the corresponding prebuilt Ruby releases byte for byte. The Ruby 4.1 preview grammar is outside this released-interpreter baseline.

The source-built Ruby 3.2.11 interpreter produced complete normalized parser traces for 7,479 corpus files. Its debug printer aborted before reaching the invalid syntax in `mutants/m0347.rb`. The normal `compile_file` run reported a syntax error for that file.

## Syntrix comparison

Syntrix matched all 67,320 parse.y verdicts with the Prism 2.1.0 gem. `known_divergences.yml` was empty for this comparison.

Against embedded Prism, Syntrix differed on one of 7,480 files for Ruby 3.4.13 and on the same file for Ruby 4.0.10. Embedded Prism accepted `mutants/m1486.rb`. The parse.y parser rejected line 17 with `syntax error, unexpected local variable or method, expecting '('`. Syntrix rejected the file under both target versions.

To reproduce the historical corpus, use only the six standard-library pins through Ruby 3.2.11 and the Ruby 3.4.9 snapshot listed above. Run `tools/oracle.rb` under each CRuby interpreter against the corpus. Keep the parse.y and Prism results in separate directories, with files named by release series such as `3.4.tsv`. Pass the corpus and the relevant result directory to `tools/compare_oracle.rb`, setting `SYNTRIX_ORACLE_VERSIONS` to the comma-separated set of series to compare. [Oracle runner](../tools/oracle.rb) · [Comparison script](../tools/compare_oracle.rb)

## Native parser and corpus

Build the current corpus with `bundle exec rake corpus:build`. The mutation generator reads tokens from Syntrix's parser and uses seed 42. The corpus includes the standard library for every pinned grammar, a Ruby 3.4.9 snapshot, the matrix fixtures, and ten generated flexr lexers. [Corpus generator](../tools/build_corpus.rb) · [Grammar and source pins](../data/tables/manifest.json)

The native corpus used for the 0.2.0 comparison contains 10,460 files, including 2,000 seeded mutations. Syntrix matched all 104,600 CRuby verdicts across the ten targets. Its corpus manifest SHA-256 is `437e903c3ddbc3db2a5d36492e973eb9e19310e1b0bb8c93522b48bd6dfd0802`.

Run `tools/oracle.rb corpus/generated` with each pinned CRuby executable and save its output under `tmp/oracle/results` as `<series>.tsv`. Pass `--parser=parse.y` for Ruby 3.4 and later. Use the pinned Ruby 4.1.0-preview2 commit for the 4.1 target. `bundle exec rake oracle:compare` checks all ten targets. CI also compares a normalized parser trace for Ruby 3.2.11. [CRuby oracle workflow](../.github/workflows/oracle.yml)

With Ruby 3.4.9 on Apple Silicon, `rake bench` measured the following warm checks against the Ruby 2.5 target. Each figure is the median of five batches of ten checks, in milliseconds per 1,000 lines.

| Input | YJIT disabled | YJIT enabled |
| --- | ---: | ---: |
| `optparse.rb` | 54.41 | 35.10 |
| Generated flexr `ruby_subset.rb` | 96.62 | 61.11 |
