#!/usr/bin/env bash
# Wrap a Betterbird install in an AppImage. The payload carries its own NSS/moz
# libraries (betterbird/dependentlibs.list), so this unpacks the upstream tarball,
# stages files and runs appimagetool; nothing compiles.
set -euo pipefail

APPDIR=AppDir
DISTDIR=dist
CACHEDIR=.cache
ICON_ID=org.betterbird.Betterbird

# Continuous build of appimagetool; %ARCH% is replaced below so no version or
# architecture string is baked into the commands. Point APPIMAGETOOL at a local
# copy to skip the download.
APPIMAGETOOL_URL='https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-%ARCH%.AppImage'

# Extracted tree to package. SOURCE_DIR=/path/to/betterbird ./build.sh packages a
# tree kept elsewhere; left alone, it is the directory extracted from the tarball
# in this directory.
SOURCE_DIR=${SOURCE_DIR:-betterbird}

die() {
  echo "build.sh: $1" >&2
  exit 1
}

if [ "${1-}" = "-h" ] || [ "${1-}" = "--help" ]; then
  cat <<'USAGE'
Usage: ./build.sh [-h|--help]

Builds dist/Betterbird-<version>-<arch>.AppImage from a Betterbird Linux tarball.
The version comes from platform.ini (Milestone=), the architecture from uname -m.

Put the downloaded archive in this directory and run ./build.sh:

  betterbird-153.8.0esr-bb14.en-US.linux-x86_64.tar.xz

It is unpacked into ./betterbird/ (gitignored) if that directory does not exist
yet, packaged, and a prompt at the end offers to remove ./betterbird and AppDir.
dist/*.AppImage and .cache/appimagetool are always kept. Keep the archive: each
rebuild extracts from it again.

Environment:
  SOURCE_DIR     Extracted tree to package (default: ./betterbird). Point it at a
                 tree elsewhere to build without copying it into place; that
                 directory is never created, extracted into, or deleted here.
  APPIMAGETOOL   Path to appimagetool. Default: .cache/appimagetool-<arch>.AppImage,
                 downloaded on first use; set it to build offline.

Prerequisites: sudo ./setup-debian.sh (squashfs-tools, curl, xz-utils, libfuse2).
The script never runs the result; launch dist/*.AppImage yourself.
USAGE
  exit 0
fi
# Anything else would otherwise be ignored, which hides a mistyped flag.
if [ "$#" -gt 0 ]; then
  die "unexpected argument: $* (see --help)"
fi

# No tree yet: unpack the upstream archive. Its single top-level directory is
# betterbird/, so it lands where the rest of this script expects it. Only for the
# default SOURCE_DIR - a path supplied by the user is theirs to place, not ours to
# create or delete.
if [ ! -f "$SOURCE_DIR/platform.ini" ] && [ "$SOURCE_DIR" = betterbird ]; then
  archives=()
  for f in betterbird-*.linux-*.tar.*; do
    # An unmatched glob leaves the pattern itself behind, so test before keeping.
    if [ -f "$f" ]; then
      archives+=("$f")
    fi
  done
  case "${#archives[@]}" in
    0)
      die "no ./betterbird and no betterbird-<version>-*.linux-*.tar.* here: download the upstream Linux tarball into $PWD"
      ;;
    1) ;;
    *) die "several upstream tarballs here (${archives[*]}); keep only the release to package" ;;
  esac
  # A stale or half-extracted tree is replaced, not merged with a fresh one -
  # merging would mix two releases into one image. This branch only runs for the
  # generated ./betterbird, so whatever is there is build output, and the archive
  # in this directory can reproduce it.
  if [ -d "$SOURCE_DIR" ]; then
    echo "build.sh: removing stale ./$SOURCE_DIR (no platform.ini) before extracting ${archives[0]}"
    rm -rf -- "$SOURCE_DIR"
  fi
  echo "build.sh: extracting ${archives[0]}"
  tar -xf "${archives[0]}"
fi

[ -f "$SOURCE_DIR/platform.ini" ] || die "no platform.ini in $SOURCE_DIR (check SOURCE_DIR)"
[ -x "$SOURCE_DIR/betterbird" ] || die "$SOURCE_DIR/betterbird missing or not executable"
# libxul.so is the payload: without it this is a directory, not an install.
[ -f "$SOURCE_DIR/libxul.so" ] || die "$SOURCE_DIR/libxul.so missing: not an extracted Betterbird tree"

machine=$(uname -m)
case "$machine" in
  x86_64 | aarch64) ARCH=$machine ;;
  *) die "unsupported architecture: $machine (appimagetool ships x86_64 and aarch64 only)" ;;
esac

VERSION=$(awk '/^Milestone=/ { sub(/^Milestone=/, ""); print; exit }' "$SOURCE_DIR/platform.ini")
[ -n "$VERSION" ] || die "could not read Milestone from $SOURCE_DIR/platform.ini"

# StartupWMClass comes from RemotingName in application.ini, the D-Bus name a
# running instance registers. It is derived rather than guessed, and still needs
# confirming against a live window with `xprop WM_CLASS`: a wrong value splits
# taskbar entries instead of grouping them.
WM_CLASS=$(awk '/^RemotingName=/ { sub(/^RemotingName=/, ""); print; exit }' "$SOURCE_DIR/application.ini")
[ -n "$WM_CLASS" ] || die "could not read RemotingName from $SOURCE_DIR/application.ini"

# Clean rebuild, and never in place: the source tree is only ever read from.
rm -rf "$APPDIR"
PAYLOAD="$APPDIR/usr/lib/betterbird"
mkdir -p "$PAYLOAD"
cp -a "$SOURCE_DIR/." "$PAYLOAD/"

# Mozilla's updater cannot write into a read-only AppImage, so it has to be off:
# updates happen by rebuilding. policies.json is generated here, which is why the
# *.json rule in .gitignore costs nothing.
mkdir -p "$PAYLOAD/distribution"
printf '%s\n' '{"policies":{"DisableAppUpdate":true}}' >"$PAYLOAD/distribution/policies.json"

ICONS_SRC="$SOURCE_DIR/chrome/icons/default"
[ -d "$ICONS_SRC" ] || die "no icon directory: $ICONS_SRC"

# Sizes come from the tree (default<NN>.png) rather than a hardcoded list, so a
# payload shipping other sizes just works. The largest doubles as the AppDir-root
# icon appimagetool uses for desktop integration.
largest=0
for png in "$ICONS_SRC"/default[0-9]*.png; do
  size=${png##*/}
  size=${size%.png}
  size=${size#default}
  # Upstream owns these filenames; a non-numeric tail must not reach -gt.
  case "$size" in
    '' | *[!0-9]*) continue ;;
  esac
  install -Dm644 "$png" "$APPDIR/usr/share/icons/hicolor/${size}x${size}/apps/$ICON_ID.png"
  if [ "$size" -gt "$largest" ]; then
    largest=$size
  fi
done
[ "$largest" -gt 0 ] || die "no default<NN>.png icons in $ICONS_SRC"
install -m644 "$ICONS_SRC/default$largest.png" "$APPDIR/$ICON_ID.png"
if [ -f "$ICONS_SRC/default.svg" ]; then
  install -Dm644 "$ICONS_SRC/default.svg" "$APPDIR/usr/share/icons/hicolor/scalable/apps/$ICON_ID.svg"
fi

# One $ICON_ID for the filename, Icon= and the installed icons: they must agree or
# the launcher shows a generic icon.
cat >"$APPDIR/$ICON_ID.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Betterbird
GenericName=Email
Comment=Read and write mail, news and calendar data
Exec=betterbird %u
Icon=$ICON_ID
Terminal=false
Categories=Network;Email;
MimeType=x-scheme-handler/mailto;message/rfc822;
StartupWMClass=$WM_CLASS
EOF

# AppRun execs betterbird, not betterbird-bin. In the upstream tree betterbird is
# a 5.4 KiB executable (mode 0755) beside a 573 KiB betterbird-bin: the entry point
# Mozilla ships for an install. Its contents are binary, so what it does before
# exec'ing was not read - only that it is the file meant to be run. No
# LD_LIBRARY_PATH: the payload resolves its own libraries from its own directory.
cat >"$APPDIR/AppRun" <<'APPRUN'
#!/bin/sh
HERE=$(readlink -f "$0")
HERE=${HERE%/*}
exec "$HERE/usr/lib/betterbird/betterbird" "$@"
APPRUN
chmod 755 "$APPDIR/AppRun"

TOOL=${APPIMAGETOOL:-$CACHEDIR/appimagetool-$ARCH.AppImage}
if [ ! -f "$TOOL" ]; then
  command -v curl >/dev/null ||
    die "curl is needed to fetch appimagetool; or set APPIMAGETOOL=/path/to/appimagetool.AppImage"
  url=${APPIMAGETOOL_URL//%ARCH%/$ARCH}
  mkdir -p "$CACHEDIR"
  echo "build.sh: downloading $url"
  # .part then mv: an interrupted download must not be cached as the tool.
  curl -fL --retry 3 -o "$TOOL.part" "$url"
  # curl leaves mode 0644; appimagetool has to be executable to run.
  chmod 755 "$TOOL.part"
  mv "$TOOL.part" "$TOOL"
fi
# Only reachable for a user-supplied APPIMAGETOOL, which may lack the bit.
[ -x "$TOOL" ] || die "$TOOL is not executable; chmod +x it, or point APPIMAGETOOL at a working copy"

mkdir -p "$DISTDIR"
OUT="$DISTDIR/Betterbird-$VERSION-$ARCH.AppImage"
rm -f "$OUT"
# ARCH is passed explicitly: the AppDir root holds only scripts and an icon, so
# appimagetool cannot infer the architecture from binaries there.
ARCH=$ARCH "$TOOL" "$APPDIR" "$OUT"

echo "build.sh: wrote $OUT"

# Opt-in tidy-up. The extracted tree is ~320 MB and AppDir/ a copy of it, so ask;
# only when stdin is a terminal, since an automated run must not block on a
# question nobody can answer (hence the read fallback). .cache keeps appimagetool
# for offline rebuilds; dist keeps the result. A SOURCE_DIR from outside this
# directory belongs to the user and is never removed.
if [ -t 0 ]; then
  read -r -p "build.sh: remove ./betterbird and AppDir/ (keeps $OUT and .cache)? [y/N] " reply || reply=
  case "$reply" in
    y | Y)
      rm -rf "$APPDIR"
      if [ "$SOURCE_DIR" = betterbird ]; then
        rm -rf -- "$SOURCE_DIR"
      fi
      ;;
  esac
fi
