#!/usr/bin/env bash
# What does this tree expect from the distro? Run it on your own host: ldd in
# any other environment says nothing about yours.
#
#   ./check-libs.sh [tree]     (default: betterbird, extracted if needed)
set -euo pipefail

TREE=${1:-betterbird}

die() {
  echo "check-libs.sh: $1" >&2
  exit 1
}

# Nothing to inspect yet, so unpack the upstream archive first, as build.sh does.
# Duplicated rather than shared so this script stays copyable to another host on
# its own; if the glob or the rules change, build.sh is where that decision lives.
# Only for the default ./betterbird: a path named on the command line is not ours
# to create, and never ours to delete.
if [ ! -f "$TREE/platform.ini" ] && [ "$TREE" = betterbird ]; then
  archives=()
  for f in betterbird-*.linux-*.tar.*; do
    # An unmatched glob leaves the pattern itself behind, so test before keeping.
    if [ -f "$f" ]; then
      archives+=("$f")
    fi
  done
  case "${#archives[@]}" in
    0)
      die "no ./betterbird and no betterbird-<version>-*.linux-*.tar.* here: download the upstream Linux tarball into $PWD, or pass a tree to inspect"
      ;;
    1) ;;
    *) die "several upstream tarballs here (${archives[*]}); keep only the one matching the tree you mean" ;;
  esac
  # A half-extracted tree would report nothing missing simply because there is
  # nothing in it to link, which reads as a clean bill of health.
  if [ -d "$TREE" ]; then
    echo "check-libs.sh: removing stale ./$TREE (no platform.ini) before extracting ${archives[0]}"
    rm -rf -- "$TREE"
  fi
  echo "check-libs.sh: extracting ${archives[0]}"
  tar -xf "${archives[0]}"
fi

[ -d "$TREE" ] || die "no such directory: $TREE"

tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT

# Every executable and shared object in the tree. The bundled libraries sit next
# to them, so anything still reported "not found" is a genuine distro dependency.
# ldd exits non-zero on the payload's data files, hence `|| true`.
find "$TREE" -type f \( -name '*.so*' -o -perm -u+x \) -print0 |
  {
    while IFS= read -r -d '' elf; do
      ldd "$elf" 2>/dev/null |
        sed -n 's/^[[:space:]]*\([^ ]*\)[[:space:]]*=>[[:space:]]*not found$/\1/p' || true
    done
  } >>"$tmp"

if [ ! -s "$tmp" ]; then
  echo "Nothing unresolved in $TREE. Either the host already has everything, or"
  echo "run this on the machine that will actually launch Betterbird."
  exit 0
fi

echo 'Unresolved shared objects, and the Debian package to try:'
sort -u "$tmp" | while IFS= read -r lib; do
  case "$lib" in
    libgtk-3.so*) echo "$lib -> libgtk-3-0 (trixie: libgtk-3-0t64)" ;;
    libglib-2.0.so* | libgobject-2.0.so* | libgio-2.0.so*) echo "$lib -> libglib2.0-0 (trixie: libglib2.0-0t64)" ;;
    libX11.so* | libxcb.so* | libXext.so* | libXi.so* | libXrandr.so* | libXrender.so* | libXcursor.so*) echo "$lib -> X11/xcb stack, pulled in by libgtk-3-0" ;;
    libXtst.so*) echo "$lib -> libxtst6 (trixie: libxtst6t64)" ;;
    libXss.so*) echo "$lib -> libxss1" ;;
    libasound.so*) echo "$lib -> libasound2 (trixie: libasound2t64)" ;;
    libpulse*.so*) echo "$lib -> libpulse0" ;;
    libdbus-1.so*) echo "$lib -> libdbus-1-3" ;;
    libfontconfig.so*) echo "$lib -> libfontconfig1" ;;
    libfreetype.so*) echo "$lib -> libfreetype6" ;;
    libGL.so*) echo "$lib -> libgl1" ;;
    libEGL.so*) echo "$lib -> libegl1" ;;
    libdrm.so* | libgbm.so*) echo "$lib -> libdrm2 / libgbm1" ;;
    libwayland-client.so*) echo "$lib -> libwayland-client0" ;;
    libcups.so*) echo "$lib -> libcups2 (trixie: libcups2t64)" ;;
    *) echo "$lib -> unknown; ask 'apt-file search $lib'" ;;
  esac
done
