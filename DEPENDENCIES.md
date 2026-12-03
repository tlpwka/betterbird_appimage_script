# Dependencies

Two lists: what the build needs, and what running Betterbird needs. The build-time
rows are ordinary Debian packages and can be checked with `apt-cache policy`. The
run-time rows are claims to audit, not facts confirmed by ELF inspection.

Method for the run-time list: derived from the payload's own files
(`betterbird/dependentlibs.list`, `libmozgtk.so`, `libmozwayland.so`,
`precomplete`) plus what a Mozilla toolkit of that generation links against. No
`ldd` or `readelf` run confirmed any row below. Status column:

- **artifact** - a file in the payload names this dependency family.
- **unverified** - plausible for a Mozilla/GTK3 payload; nothing checked it.

Settle both columns on your host with `./check-libs.sh` (extracts the payload from
the archive in this directory if `betterbird/` is not present, then prints what it
cannot resolve) and `apt-cache policy <name>` (prints whether a name exists).

## t64 spellings

Debian's 64-bit time_t transition suffixed many shared-library packages with `t64`
on trixie and later. The variant column below is the spelling to try, not a
verified package index: `setup-debian.sh` probes plain name first, then `<name>t64`,
and installs whichever apt has a candidate for. Confirm any row:

    apt-cache policy libasound2 libasound2t64

## Build-time

| Package | t64 variant | Why |
|---|---|---|
| `tar` | none | unpacks the upstream `.tar.xz` into `./betterbird/` |
| `xz-utils` | none | xz decompression behind `tar -xf` |
| `squashfs-tools` | none | `mksquashfs` builds the type-2 image inside the AppImage |
| `curl` | none | downloads appimagetool into `.cache/` (skipped when `APPIMAGETOOL` is set) |
| `libfuse2` | probe `libfuse2t64` | appimagetool is itself an AppImage and needs FUSE2 to start |
| `ca-certificates` | none | TLS for the download above |
| `shellcheck` | none | static checks on these scripts; nothing at build time otherwise |

## Run-time

Libraries Betterbird links against that are **not** in `dependentlibs.list`, so
Debian must provide them.

| Package | t64 variant | Why | Status |
|---|---|---|---|
| `libgtk-3-0` | `libgtk-3-0t64` | GTK3 toolkit; the payload ships only `libmozgtk.so`, a thin wrapper | artifact |
| `libglib2.0-0` | `libglib2.0-0t64` | GLib main loop and GObject layer under GTK3 | artifact |
| `libx11-6` | probe | X11 client library for the X backend | unverified |
| `libxcb1` | probe | xcb transport, used directly as well as via GTK3 | unverified |
| `libxext6`, `libxi6`, `libxrandr2`, `libxrender1`, `libxcursor1` | probe | X extensions GTK3 and the payload use; normally pulled in by `libgtk-3-0` | unverified |
| `libxtst6` | `libxtst6t64` | XTEST, for idle detection / sleep inhibition | unverified |
| `libxss1` | none | ScreenSaver extension, same purpose on X11 | unverified |
| `libasound2` | `libasound2t64` | ALSA output; audio is not in the bundled set | artifact |
| `libpulse0` | probe | PulseAudio backend preferred over raw ALSA | unverified |
| `libdbus-1-3` | none | D-Bus session bus: notifications, portal file picker, power state | artifact |
| `libfontconfig1` | none | font matching; the payload ships only `fonts/TwemojiMozilla.ttf` | artifact |
| `libfreetype6` | probe | glyph rasterisation behind fontconfig | unverified |
| `libgl1`, `libegl1` | none | OpenGL/EGL for WebGL and compositing (`glxtest` probes them) | artifact |
| `libdrm2`, `libgbm1` | none | DRM/GBM for the GPU process on X11 and Wayland alike | unverified |
| `libwayland-client0` | none | Wayland client library behind the shipped `libmozwayland.so` | artifact |
| `libcups2` | `libcups2t64` | printing backend | unverified |

Deliberately not listed: `zlib1g`, `liblzma5`, `libbz2-1.0`. They are usually
present already or arrive with the packages above; if `check-libs.sh` names one, it
belongs in this table.

## Shipped inside the payload - do not install a Debian substitute

`betterbird/dependentlibs.list` names 14 libraries Betterbird loads from its own
directory: `libnspr4 libplc4 libplds4 libmozsandbox libgkcodecs liblgpllibs
libnssutil3 libnss3 libsmime3 libmozsqlite3 libssl3 libmozgtk libmozwayland
libxul`. The tree also carries `libfreeblpriv3.so`, `libsoftokn3.so`, `librnp.so`,
`libmozavcodec.so` and `libmozavutil.so`, which are not in that list but are
bundled all the same.

So NSS, NSPR, SQLite, OpenPGP (RNP) and the codecs come from Betterbird itself: apt
must not be asked to provide them, and mixing a distro `libnss3` into the payload
directory is how version-mismatch crashes start.
