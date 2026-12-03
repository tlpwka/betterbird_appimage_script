# Betterbird as an AppImage

Turns a Betterbird Linux install into a single-file AppImage with plain
`appimagetool`. Nothing is compiled: the payload carries its own NSS/moz
libraries (`betterbird/dependentlibs.list`), so the scripts unpack the upstream
tarball, stage it, and add `AppRun`, a desktop entry, icons and an update-
disabling policy. System libraries Betterbird still links against - GTK3, X11,
ALSA and friends - come from Debian via `setup-debian.sh`.

A build of `betterbird-153.8.0esr-bb14.en-US.linux-x86_64.tar.xz` completed and
ran on Debian x86_64, including profile selection with `-no-remote -p`.

Lint the scripts before building them yourself - no shell was available where they
were written, so they have never been checked:

    bash -n build.sh setup-debian.sh check-libs.sh
    shellcheck build.sh setup-debian.sh check-libs.sh

## Prerequisites

    sudo ./setup-debian.sh

Installs build tools (tar, xz-utils, squashfs-tools, curl, libfuse2, shellcheck)
and the run-time libraries Betterbird expects from Debian. Root is required; the
script checks `EUID` instead of calling `sudo` for you, is safe to re-run, and
copes with Debian's `t64` package renames by asking apt which spelling has a
candidate. It prints which packages were missing versus already installed. What
each one is for: `DEPENDENCIES.md`.

## Build

Download the upstream Linux tarball and put it in the project root:

    betterbird-153.8.0esr-bb14.en-US.linux-x86_64.tar.xz

Then:

    ./build.sh

The archive is unpacked into `./betterbird/` (gitignored) if that directory does
not exist yet; a leftover tree without `platform.ini` is removed and re-extracted.
It is then staged under `AppDir/usr/lib/betterbird/` and packed. Output lands
in `dist/`, named from the version in `platform.ini` and the architecture:
`dist/Betterbird-153.8.0-x86_64.AppImage`. When it finishes you are asked whether
to remove `./betterbird` and `AppDir/`; `dist/*.AppImage` and `.cache/appimagetool`
are always kept, and answering yes is safe - the next build extracts from the
archive again. Keep the archive in place for that reason.

To package a tree kept elsewhere instead: `SOURCE_DIR=/path/to/betterbird
./build.sh`. That directory is only read from - never created, extracted into or
deleted.

appimagetool is downloaded once into `.cache/`; set
`APPIMAGETOOL=/path/to/appimagetool-x86_64.AppImage` to skip the download. Note
that appimagetool also fetches its runtime from GitHub at build time, so a fully
offline build needs its documented `APPIMAGETOOL_RUNTIME_FILE` as well.

## Run it

    ./dist/Betterbird-153.8.0-x86_64.AppImage

To pick which profile to use, or start fresh:

    ./dist/Betterbird-153.8.0-x86_64.AppImage -no-remote -p

`AppRun` forwards its arguments to Betterbird, so Mozilla's own flags go after the
AppImage path. `-no-remote` also avoids joining an already-running instance.

On a host without FUSE2 (most modern Debian desktops; see troubleshooting):

    ./dist/Betterbird-153.8.0-x86_64.AppImage --appimage-extract-and-run

The AppImage is mounted read-only at an arbitrary path. Anything Betterbird
writes - profile, cache, extensions - goes to your home directory.

### Install it properly with Gear Lever

For regular use, [Gear Lever](https://github.com/gcarq/gearlever) (a graphical
tool, or `gearlever` via Flatpak/AppImage) integrates the file: it moves it into a
managed directory, registers the desktop entry and icon, and updates the AppImage
in place when you build a new one. That is worth doing rather than launching from
a shell each time, because the desktop entry written at build time
(`org.betterbird.Betterbird.desktop`, with `x-scheme-handler/mailto`) only becomes
useful once something installs it.

## Profile location

`application.ini` sets `Profile=thunderbird`, so profiles live in `~/.thunderbird`
and the profile manager reads `~/.thunderbird/profiles.ini`. That path contains no
version, so it survives rebuilds and upgrades, and it is the same directory a
packaged Thunderbird or Betterbird uses: switching between the AppImage and a
`.deb` install keeps your accounts and mail. Nothing is stored next to the binary,
which could not be written to anyway.

## Updating

There is no in-app update (see troubleshooting). To move to a new release:

1. Download the new upstream Linux tarball into the project root, removing or
   moving the old one - `build.sh` refuses to guess when several archives are
   present.
2. `./build.sh`. A leftover `./betterbird/` is replaced by the new extraction, and
   the output filename follows `platform.ini`, so no script edit is needed.

## Troubleshooting

**Sandbox failures.** The payload ships `libmozsandbox.so`. Its seccomp and
user-namespace setup can fail inside the AppImage's mount namespace, or on hosts
where unprivileged user namespaces are restricted (Debian 12+ with certain
AppArmor settings), usually as a content or GPU process crash mentioning
`Sandbox` or `libmozsandbox`. Do not bake a fix into `AppRun`; that would ship a
permanently unsandboxed mail client. Try per invocation:

    MOZ_DISABLE_CONTENT_SANDBOX=1 ./dist/Betterbird-...AppImage   # one process type
    MOZ_DISABLE_GPU_SANDBOX=1 ./dist/Betterbird-...AppImage
    MOZ_DISABLE_RDD_SANDBOX=1 ./dist/Betterbird-...AppImage

`--no-sandbox` as an argument turns them off together. Both weaken the isolation of
a program that handles untrusted mail and attachments, so prefer fixing userns
(`sysctl kernel.unprivileged_userns_clone=1`) or running with
`--appimage-extract-and-run`, and leave the sandbox on.

**No FUSE2.** The type-2 runtime mounts through FUSE2. Debian ships FUSE3 by
default, so `libfuse2` may be absent: install it (probe
`apt-cache policy libfuse2 libfuse2t64`) or skip mounting entirely with
`--appimage-extract-and-run`, which unpacks to a temporary directory and runs from
there. The same applies to appimagetool itself if `.cache/appimagetool-*.AppImage`
refuses to start: install `libfuse2`, or extract it once and point `APPIMAGETOOL`
at the extracted binary.

**Wayland versus X11.** `libmozwayland.so` is in the payload, so a Wayland session
is used natively. If that misbehaves - missing decorations, wrong scale, clipboard
or input-method trouble - force the X11 path through GTK:

    GDK_BACKEND=x11 ./dist/Betterbird-...AppImage

Per invocation again rather than in `AppRun`, so an X11 workaround does not become
permanent. To get window icons and taskbar grouping right, check `StartupWMClass`
in the desktop entry against a live window: `xprop WM_CLASS` (from `x11-utils`) on
the Betterbird window. The value here is derived from
`RemotingName=eu.betterbird.Betterbird` in `application.ini`; if it does not match
what `xprop` prints, fix the desktop entry rather than the script that generates
it.

**No in-app updates, by design.**
`AppDir/usr/lib/betterbird/distribution/policies.json` sets `DisableAppUpdate`, so
Betterbird reports updates are disabled by policy and the About page cannot install
one. That is required: the AppImage is a read-only image, so an in-place update
could only write to a throwaway mount. Update by rebuilding.

**Read-only filesystem.** Anything that tries to write inside the payload - a
`-profile` path pointing into the AppImage, for instance - fails with a read-only
error. Profiles belong under `~/.thunderbird`.
