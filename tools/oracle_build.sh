#!/usr/bin/env bash
set -euo pipefail

oracle_root=${ORACLE_ROOT:-"$HOME/syntrix-oracle"}
jobs=${ORACLE_JOBS:-$(getconf _NPROCESSORS_ONLN)}
if [[ ! $jobs =~ ^[1-9][0-9]*$ ]]; then
  printf 'ORACLE_JOBS must be a positive integer\n' >&2
  exit 2
fi

if (( $# == 0 )); then
  set -- 2.5.9 2.6.10 2.7.8 3.0.7 3.1.7 3.2.11 3.3.14 3.4.13 4.0.10
fi

mkdir -p "$oracle_root/src"
oracle_root=$(cd "$oracle_root" && pwd -P)

build() (
  set -e
  local version=$1
  local prefix="$oracle_root/ruby-$version"
  local archive="ruby-$version.tar.gz"
  local source="ruby-$version"
  local actual
  if [[ -x "$prefix/bin/ruby" ]]; then
    actual=$("$prefix/bin/ruby" --disable-gems -e 'puts RUBY_VERSION') || return
    if [[ $actual != "${version%%-*}" ]]; then
      printf '%s contains CRuby %s, expected %s\n' "$prefix" "$actual" "$version" >&2
      return 1
    fi
    [[ -f "$prefix/.syntrix-oracle-built" ]] && return 0
  fi

  cd "$oracle_root/src" || return
  if [[ ! -f $archive ]]; then
    curl -fsSL --retry 2 -o "$archive.part" "https://cache.ruby-lang.org/pub/ruby/${version%.*}/$archive" || return
    mv "$archive.part" "$archive" || return
  fi
  if [[ ! -f "$source/.syntrix-oracle-extracted" ]]; then
    tar -xzf "$archive" || return
    touch "$source/.syntrix-oracle-extracted" || return
  fi
  cd "$source" || return
  ./configure --prefix="$prefix" --disable-install-doc --disable-dtrace --with-out-ext=openssl || return
  make -j"$jobs" || return
  printf '%s\n' 'INSTRUBY_ARGS += --exclude=gem' | make -f GNUmakefile -f - install || return
  "$prefix/bin/ruby" --disable-gems -e 'abort "Wrong CRuby version" unless RUBY_VERSION == ARGV.fetch(0)' "${version%%-*}" || return
  touch "$prefix/.syntrix-oracle-built"
)

failed=0
for version in "$@"; do
  if [[ ! $version =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[a-z]+[0-9]*)?$ ]]; then
    printf 'Invalid CRuby version: %s\n' "$version" >&2
    failed=1
    continue
  fi
  log="$oracle_root/src/build-$version.log"
  if build "$version" > "$log" 2>&1; then
    printf 'CRuby %s ready at %s/ruby-%s\n' "$version" "$oracle_root" "$version"
  else
    printf 'CRuby %s failed. See %s\n' "$version" "$log" >&2
    failed=1
  fi
done
exit "$failed"
