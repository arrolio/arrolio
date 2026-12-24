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
# Also export CC/AR as absolute wrapper paths: rb-sys-build prefers $CC/$AR
# over $CC_<target>, and watches them via rerun-if-env-changed, so a cached
# build-script output from an earlier run (that fell back to host cc)
# invalidates and recompiles.
# Prints `export ...` lines for the caller to eval; prints nothing on other
# platforms.
set -euo pipefail

# rb-sys-dock sets RUBY_TARGET to the rake platform name (arm64-darwin).
case "${RUBY_TARGET:-}" in
  arm64-darwin) target=aarch64-apple-darwin ;;
  x86_64-darwin) target=x86_64-apple-darwin ;;
  *) exit 0 ;;
esac

# The image names its default tools through CC_<target> / AR_<target>.
slug="${target//-/_}"
v="CC_${slug}"; cc_name="${!v-}"; [ -n "$cc_name" ] || cc_name="${target}-cc"
v="AR_${slug}"; ar_name="${!v-}"; [ -n "$ar_name" ] || ar_name="${target}-ar"

dir=/tmp/osxcross-shebang-tools
mkdir -p "$dir"
for name in "$cc_name" "$ar_name" "${target}-cc" "${target}-c++" "${target}-clang" "${target}-clang++" "${target}-ar" "${target}-ranlib"; do
  real="/opt/osxcross/target/bin/${name}"
  if [ ! -e "$real" ] || [ -e "$dir/$name" ]; then continue; fi
  printf '#!/bin/sh\nexec /bin/sh %s "$@"\n' "$real" > "$dir/$name"
  chmod +x "$dir/$name"
done

echo "darwin-cross-tools: shebang wrappers for $target in $dir" >&2
echo "export PATH=$dir:\$PATH"
if [ -e "$dir/$cc_name" ]; then echo "export CC=$dir/$cc_name"; fi
if [ -e "$dir/$ar_name" ]; then echo "export AR=$dir/$ar_name"; fi

# A run that fell back to the host cc left an ELF object and a GNU-ar
# archive in rb-sys's out/cc. Updating that archive in place with the
# cross llvm-ar produces a file rustc's reader rejects ("LLVM error: The
# end of the file was unexpectedly encountered"). Drop such stale dirs so
# rb-sys-build (which reruns now that CC/AR changed) regenerates them.
target_dir="${RB_SYS_CARGO_TARGET_DIR:-tmp/rb-sys-dock/${RUBY_TARGET}/target}"
if [ -d "$target_dir" ]; then
  while IFS= read -r cc_dir; do
    for obj in "$cc_dir"/*.o; do
      [ -f "$obj" ] || continue
      magic=""
      IFS= read -r -n 4 magic < "$obj" || true
      if [ "$magic" = $'\x7fELF' ]; then
        echo "darwin-cross-tools: removing stale $cc_dir (host-compiled ELF)" >&2
        rm -rf "$cc_dir"
        break
      fi
    done
  done < <(find "$target_dir" -type d -path '*/build/rb-sys/*/out/cc' 2>/dev/null)
fi
