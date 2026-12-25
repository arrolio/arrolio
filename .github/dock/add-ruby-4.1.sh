#!/usr/bin/env bash
# Build the Ruby 4.1.0 final cross-ruby (RUBY_ABI_VERSION 8) inside the
# rbsys rake-compiler-dock 1.13 image (which shipped only the 4.1.0-preview1
# cross-ruby, ABI 7).
#
# Follows rake-compiler-dock 1.13.0.rc2's Dockerfile.mri.erb: the same
# per-platform host triple, compiler flags and post-processing steps, using
# the image's Ruby 4.1.0-preview1 rbenv ruby (rake-compiler 1.3.3, patched)
# as the bootstrap ruby.
set -euo pipefail

platform="$1"

case "$platform" in
  x86_64-linux)       target=x86_64-linux-gnu;          kind=linux;  strip=-s ;;
  aarch64-linux)      target=aarch64-linux-gnu;         kind=linux;  strip=-s ;;
  arm-linux)          target=arm-linux-gnueabihf;       kind=linux;  strip=-s ;;
  x86_64-linux-musl)  target=x86_64-unknown-linux-musl; kind=linux;  strip=-s ;;
  aarch64-linux-musl) target=aarch64-linux-musl;        kind=linux;  strip=-s ;;
  arm-linux-musl)     target=arm-linux-musleabihf;      kind=linux;  strip=-s ;;
  arm64-darwin)       target=aarch64-apple-darwin;      kind=darwin; strip= ;;
  x86_64-darwin)      target=x86_64-apple-darwin;       kind=darwin; strip= ;;
  x64-mingw-ucrt)     target=x86_64-w64-mingw32;        kind=mingw;  strip=-s ;;
  aarch64-mingw-ucrt) target=aarch64-w64-mingw32;       kind=mingw;  strip= ;;
  *) echo "unsupported platform: $platform" >&2; exit 1 ;;
esac

export CPPFLAGS=''
export CFLAGS="-O1 -fno-omit-frame-pointer -fno-fast-math -fstack-protector-strong ${strip}"
export LDFLAGS="-pipe ${strip}"
case "$kind" in
  mingw)
    export CPPFLAGS='-DSIZEOF_RB_LEN_T=8 -D__USE_MINGW_ANSI_STDIO=1'
    export LIBS='-l:libssp.a -lpthread'
    ;;
  darwin)
    export CC="${target}-clang"
    ;;
esac
export MAKE='make V=1'

bash -c "
  rbenv shell 4.1.0-preview1 &&
  rake-compiler cross-ruby VERSION=4.1.0 HOST=${target} &&
  rm -rf ~/.rake-compiler/builds ~/.rake-compiler/sources
"

# Post-processing from rake-compiler-dock 1.13.0.rc2's Dockerfile.mri.erb,
# scoped to the new 4.1.0 cross-ruby.
for d in /usr/local/rake-compiler/ruby/*/ruby-4.1.0; do
  [ -d "$d" ] || continue

  if [ "$kind" = linux ]; then
    # Avoid linking against libruby shared object.
    find "$d" -name libruby.so -print0 | xargs -0 -r rm
    find "$d" -name libruby-static.a | while read -r f; do
      cp "$f" "$(echo "$f" | sed s/-static//)"
    done
    find "$d" -name libruby.a | while read -r f; do
      ar t "$f" | xargs ar d "$f"
    done
    find "$d" -name mkmf.rb | while read -r f; do
      sed -i ':a;N;$!ba;s/TRY_LINK = [^\n]*\n[^\n]*\n[^\n]*LOCAL_LIBS)/& -lruby-static -lpthread -lrt -ldl -latomic/' "$f"
    done
  fi

  if [ "$kind" = mingw ]; then
    # RubyInstaller doesn't install libgcc -> link it static.
    find "$d" -name rbconfig.rb | while read -r f; do
      sed -i 's/."LDFLAGS". = "/&-static-libgcc /' "$f"
    done
    # Don't link to static libruby.
    find "$d" -name 'lib*-ruby*.dll.a' | while read -r f; do
      mv "$f" "$(echo "$f" | sed s/.dll//)"
    done
  fi

  if [ "$kind" = darwin ]; then
    # For rubies which use -bundle_loader on darwin.
    find "$d" -name rbconfig.rb | while read -r f; do
      sed -E -i 's/(\["EXTDLDFLAGS"\] = ".*)(-bundle_loader)/\1-Wl,-flat_namespace \2/' "$f"
    done
  fi
done

if [ "$platform" = arm64-darwin ] &&
   ! grep -q 'rbconfig-arm64-darwin-4\.1\.0' /usr/local/rake-compiler/config.yml; then
  # The cross-ruby may report its platform as aarch64-darwin (as in
  # rake-compiler-dock 1.13.0.rc2's template); add the arm64-darwin alias.
  grep -E 'rbconfig-aarch64-darwin-4\.1\.0' /usr/local/rake-compiler/config.yml |
    sed 's/rbconfig-[a-z0-9_]*-darwin/rbconfig-arm64-darwin/' >> /usr/local/rake-compiler/config.yml
fi

# Sanity: the config must map Ruby 4.1.0 to the final 4.1.0 cross-ruby
# (rbconfig entries for 4.1.0 whose path is the final ruby-4.1.0 build —
# not the base image's ruby-4.1.0-preview1).
if ! grep -q 'rbconfig-.*-4\.1\.0' /usr/local/rake-compiler/config.yml; then
  echo "config.yml has no 4.1.0 entry" >&2
  exit 1
fi
if grep -E 'rbconfig-[^ ]*-4\.1\.0' /usr/local/rake-compiler/config.yml | grep -vq 'ruby-4\.1\.0/lib/ruby/'; then
  echo "config.yml still maps 4.1.0 to a non-final cross-ruby" >&2
  exit 1
fi
