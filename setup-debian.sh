#!/usr/bin/env bash
# Install what is needed to build and run the AppImage on Debian.
# Idempotent: a second run reports every package as already installed.
set -euo pipefail

if [ "$EUID" -ne 0 ]; then
  echo "setup-debian.sh: needs root; run exactly: sudo ./setup-debian.sh" >&2
  exit 1
fi

export DEBIAN_FRONTEND=noninteractive

# Build-time only. tar/xz-utils unpack the upstream .tar.xz, squashfs-tools builds
# the type-2 image, curl fetches appimagetool, libfuse2 is needed because
# appimagetool is itself an AppImage; the linter package below runs the static
# checks. Never write "# shellcheck" in prose here - that prefix is parsed as a
# directive (SC1072/SC1073).
BUILD_PACKAGES=(curl ca-certificates tar xz-utils squashfs-tools libfuse2 shellcheck)

# Run-time: libraries the payload links against that are NOT in
# betterbird/dependentlibs.list, so Debian has to provide them. See
# DEPENDENCIES.md for why each is here; ./check-libs.sh reports what a given host
# is still missing.
RUNTIME_PACKAGES=(
  libgtk-3-0 libglib2.0-0 libx11-6 libxcb1 libxext6 libxi6 libxrandr2
  libxrender1 libxcursor1 libxtst6 libxss1 libasound2 libpulse0
  libdbus-1-3 libfontconfig1 libfreetype6 libgl1 libegl1 libdrm2 libgbm1
  libwayland-client0 libcups2
)

# The 64-bit time_t transition suffixed shared-library packages with t64 on
# trixie and later, so any single hardcoded list resolves on exactly one
# release. Ask apt which spelling has a candidate rather than reading the
# codename: plain name first (still current on bookworm), then the suffix.
resolve_pkg() {
  local pkg=$1 cand out
  for cand in "$pkg" "${pkg}t64"; do
    # `|| true`: apt-cache exits non-zero for an unknown name, and pipefail would
    # otherwise turn a probe that found nothing into a script-killing failure.
    out=$(apt-cache policy "$cand" 2>/dev/null | sed -n 's/^ *Candidate: //p' || true)
    case "$out" in
      '' | '(none)') ;;
      *)
        printf '%s\n' "$cand"
        return 0
        ;;
    esac
  done
  return 1
}

is_installed() {
  local status
  # Capture then match instead of `dpkg-query | grep -q`: grep's early exit can
  # SIGPIPE dpkg-query, and pipefail would report an installed package as missing.
  # Escaped \$ so the shell does not expand ${Status} before dpkg-query sees it.
  status=$(dpkg-query -W -f="\${Status}\n" -- "$1" 2>/dev/null || true)
  case "$status" in
    *"install ok installed"*) return 0 ;;
  esac
  return 1
}

# Candidate probing and installing both need current lists, which a fresh box may
# not have. A failure here is not fatal: an offline re-run should still report the
# packages already present rather than die on a network error.
apt-get update -qq || echo "setup-debian.sh: apt-get update failed; continuing with cached lists" >&2

present=() missing=() unresolved=()

classify() {
  local pkg=$1 cand
  # `|| true` and the empty-string test instead of `if ! resolve_pkg`: a function
  # called in an if-condition runs with errexit off, which is easy to misread.
  cand=$(resolve_pkg "$pkg" || true)
  if [ -z "$cand" ]; then
    unresolved+=("$pkg")
    return 0
  fi
  if is_installed "$cand"; then
    present+=("$cand")
  else
    missing+=("$cand")
  fi
}

for pkg in "${BUILD_PACKAGES[@]}" "${RUNTIME_PACKAGES[@]}"; do
  classify "$pkg"
done

if [ ${#missing[@]} -gt 0 ]; then
  apt-get install -y -- "${missing[@]}"
fi

printf 'already installed (%2d): %s\n' "${#present[@]}" "${present[*]:-none}"
printf 'installed now     (%2d): %s\n' "${#missing[@]}" "${missing[*]:-none}"
if [ ${#unresolved[@]} -gt 0 ]; then
  # Neither spelling exists here. Not fatal: the library may ship under another
  # name, and only ldd on this host settles the run-time list anyway.
  printf 'no apt candidate (%2d): %s\n' "${#unresolved[@]}" "${unresolved[*]}"
  echo "setup-debian.sh: check DEPENDENCIES.md, then ./check-libs.sh after building."
fi
