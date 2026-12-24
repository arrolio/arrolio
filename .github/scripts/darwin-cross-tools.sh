#!/usr/bin/env bash
# In the darwin cross containers, osxcross installs tools such as
# aarch64-apple-darwin-cc and aarch64-apple-darwin-ar as tiny shell scripts
# without a #! line. Running them from a shell works, but a direct execve()
# (Rust's Command::spawn / posix_spawn) fails with ENOEXEC. rb-sys-build
# probes its CC/AR that way; on failure it silently falls back to the host
# Linux cc/ar, which compiles Ruby 4.1's stable-API shim (compiled.c) into
# an ELF object the Mach-O linker cannot use.
#
# Put shebang wrappers for those tools ahead of the originals in PATH.
# Prints an `export PATH=...` line for the caller to eval; prints nothing on
# other platforms.
set -euo pipefail

# rb-sys-dock sets RUBY_TARGET to the rake platform name (arm64-darwin).
case "${RUBY_TARGET:-}" in
  arm64-darwin) target=aarch64-apple-darwin ;;
  x86_64-darwin) target=x86_64-apple-darwin ;;
  *) exit 0 ;;
esac

dir=/tmp/osxcross-shebang-tools
mkdir -p "$dir"
for tool in cc c++ clang clang++ ar ranlib; do
  real="/opt/osxcross/target/bin/${target}-${tool}"
  [ -e "$real" ] || continue
  printf '#!/bin/sh\nexec /bin/sh %s "$@"\n' "$real" > "$dir/${target}-${tool}"
  chmod +x "$dir/${target}-${tool}"
done
echo "darwin-cross-tools: shebang wrappers for $target in $dir" >&2
echo "export PATH=$dir:\$PATH"
