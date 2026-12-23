# ultra-media-remote

[![Latest release](https://img.shields.io/github/v/release/michael-berardi/ultra-media-remote?style=flat-square&label=release)](https://github.com/michael-berardi/ultra-media-remote/releases/latest)
[![License: MIT](https://img.shields.io/badge/license-MIT-green?style=flat-square)](LICENSE)
[![Built with Clack](https://img.shields.io/badge/built%20with-Clack%200.5.3-111111?style=flat-square)](https://github.com/michael-berardi/clack)
[![macOS 14+](https://img.shields.io/badge/macOS-14%2B_Apple_silicon-555?style=flat-square)](#install)

**Read macOS Now Playing metadata and artwork, and control playback, from one small command-line tool.**

[Install](#install) · [CLI](#cli) · [Adapter setup](#adapter-setup) · [Limits](#limits) · [Privacy](#privacy) · [Why Clack](#why-clack)

`ultra-media-remote` reports what is playing on a Mac and controls it: track
details, artwork, transport and output volume, all as JSON. It is for scripts,
agents and desktop apps that would otherwise need a separate integration for
each player.

## Install

macOS 14+ on Apple silicon:

```sh
curl -fsSL https://github.com/michael-berardi/ultra-media-remote/releases/latest/download/install.sh | sh
```

The installer checks the archive's SHA-256, puts the release in
`~/.local/share/ultra-media-remote` and the command in `~/.local/bin`, without
sudo. Run it again to update, which keeps your adapter; to remove, delete those two.

By hand: download `ultra-media-remote-<version>-macos-arm64.tar.gz` and
`SHA256SUMS` from the [latest release](https://github.com/michael-berardi/ultra-media-remote/releases/latest),
then run this in the download folder:

```sh
shasum -a 256 --ignore-missing -c SHA256SUMS
tar -xzf ultra-media-remote-*-macos-arm64.tar.gz
mkdir -p ~/.local/bin && mv ultra-media-remote ~/.local/bin/
ultra-media-remote --version
```

The archive holds one Developer ID signed binary (not notarized). Put
`~/.local/bin` on your `PATH`.

**The binary alone reports nothing playing.** Metadata and transport come from
an adapter that you build and place beside it; see
[Adapter setup](#adapter-setup). Without one, `now` prints `null`.

### Build from source

Needs [Clack 0.5.3](https://github.com/michael-berardi/clack) and the Xcode
Command Line Tools. From a checkout:

```sh
clack test .
clack build --release
cp .clack-out/ultra-media-remote ~/.local/bin/
```

## CLI

Every command prints JSON on stdout and sends diagnostics to stderr:

```sh
ultra-media-remote now            # Now Playing object, or null when idle
ultra-media-remote snapshot       # Now Playing + capabilities + volume
ultra-media-remote caps           # transport capabilities
ultra-media-remote play-pause     # also: play, pause, next, previous
ultra-media-remote seek 42        # absolute position in seconds
ultra-media-remote volume         # {"volume":number|null}
ultra-media-remote volume 0.5     # set default output volume
ultra-media-remote watch          # one JSON line each time Now Playing changes
ultra-media-remote --version      # ultra-media-remote <version>
ultra-media-remote --help
```

`now-playing`, `status` and `toggle` are aliases for `now`, `snapshot` and
`play-pause`. Transport commands print `{"command":"...","sent":true|false}`
and exit 1 when delivery failed; invalid arguments exit 2.

If `ultra-media-remote` saved you from wiring up private macOS media APIs by hand, starring the repo helps other macOS builders find it. Rough edges → [open an issue](https://github.com/michael-berardi/ultra-media-remote/issues).

## Adapter setup

The vendored [MediaRemoteAdapter](third_party/mediaremote-adapter) is launched
through `/usr/bin/perl` for metadata **and transport**. Its system entitlement
provides the modern-macOS metadata path. Build it with CMake and the Xcode toolchain:

```sh
cmake -S third_party/mediaremote-adapter -B build/adapter -DCMAKE_BUILD_TYPE=Release
cmake --build build/adapter --parallel 4
```

CMake ad-hoc signs the framework automatically. **On macOS 15.4+, full
metadata needs a Developer ID-signed adapter**, so replace that signature:

```sh
codesign --force --options runtime \
  --sign "Developer ID Application: <Your Team Name> (<Team ID>)" \
  build/adapter/MediaRemoteAdapter.framework
```

Verification on macOS 26 found empty sessions with an ad-hoc signature.
Signing does not guarantee compatibility with future OS versions.

Put these two items in a `mediaremote` directory next to the
`ultra-media-remote` binary, which the installer keeps in
`~/.local/share/ultra-media-remote/current/`:

- `third_party/mediaremote-adapter/bin/mediaremote-adapter.pl`
- `build/adapter/MediaRemoteAdapter.framework/`

The CLI looks in `ULTRA_MEDIA_REMOTE_ADAPTER_DIR` first, then in `mediaremote/`
and `lib/mediaremote/` beside the binary, then in `Resources/mediaremote/` and
`lib/mediaremote/` one directory up, which is where an app bundle keeps them.
It uses the first directory that contains both items.

Only stage trusted adapter files. Adapter JSON is treated as untrusted input:
its output is capped at 1.5 MiB, and artwork needs an `image/` MIME type with
at most 1 MiB of base64 data. Adapter subprocesses have no wall-clock deadline.

### Volume and the direct path

Reading and setting the output volume, and a direct MediaRemote fallback for
metadata, capabilities and transport, go through an optional helper named
`<binary>.swift-bridge`. It is built from the Swift package in
`native/UltraMediaRemote` by one script, which needs the Xcode Swift toolchain:

```sh
tests/clack_parity.sh --bridge-only ~/.local/bin/ultra-media-remote
```

Without the helper, `volume` prints `{"volume":null}` and the adapter is the
only source of metadata.

## Limits

- `snapshot` combines metadata, transport capabilities and volume. These are
  separate queries, not an atomic snapshot.
- With a staged adapter, `caps` reports every transport flag as available
  without asking the player. Delivery can still fail.
- `seek` takes an absolute position in seconds. `volume` uses the default
  CoreAudio output device with values in `[0, 1]`; devices without a scalar
  control report `null`.
- `watch` polls twice a second and prints a line only when the item changes.
- YouTube IDs are taken from explicit metadata identifiers. External
  video-window capture is not provided.
- MediaRemote is a private Apple framework, not a Mac App Store API. Its
  symbols and entitlement rules can change with any macOS update, so a loaded
  adapter does not promise a usable media session.

Releases up to [v0.3.0](https://github.com/michael-berardi/ultra-media-remote/tree/v0.3.0)
were also a Rust library with the same Swift bridge. That library is not part
of this checkout; pin that tag if you depend on it.

## Privacy

- No telemetry, analytics or identifiers. Track metadata stays on your Mac.
- The CLI makes no network requests and writes nothing to disk.
- Details: [PRIVACY.md](PRIVACY.md).

## Development

```sh
clack test .
clack verify .
clack build --release
.clack-out/ultra-media-remote --help
```

`src/main.cl` is the whole CLI: argument parsing, adapter discovery, validation
and the JSON output. The tests feed it recorded adapter and bridge payloads, so
they never touch a live player or change the volume.

See [CONTRIBUTING.md](CONTRIBUTING.md) and [SECURITY.md](SECURITY.md).

## Why Clack

The CLI is written in [Clack](https://github.com/michael-berardi/clack), a small
systems language that compiles straight to a native binary. It replaced an
earlier Rust build of the same commands. Measured with Clack 0.5.3 on an Apple
silicon Mac that was also doing other work (medians of 5):

- **One small binary.** The release build is 143 KiB, small enough to bundle
  inside another app next to its adapter.
- **Fast builds.** A clean release build takes about 0.7 s with the cache off
  (`clack build --release --no-cache`), a rebuild after an edit about 0.3 s.
- **No build tree.** The only output in the checkout is
  `.clack-out/ultra-media-remote`. There is no `target/` directory.
- **Contracts beside the code.** `clack verify .` reports
  `9 proved, 33 runtime checked, 0 unproved`: every contract and safety
  obligation in the CLI is either proved at compile time or checked at run time.

## License

MIT © 2026 Pareto Cybernetics. See [LICENSE](LICENSE) and
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## Third-party notices

[MediaRemoteAdapter](https://github.com/ungive/mediaremote-adapter) is vendored under `third_party/mediaremote-adapter` and redistributed under its BSD 3-Clause license (© Jonas van den Berg and contributors); see [third_party/mediaremote-adapter/LICENSE](third_party/mediaremote-adapter/LICENSE). It is invoked at runtime through `/usr/bin/perl` and is not linked into the CLI.

The CoreAudio process-tap lifecycle in `native/UltraMediaRemote` was informed by
[AudioCap](https://github.com/insidegui/AudioCap) (© 2024 Guilherme Rambo);
its permissive license is reproduced at
[`third_party/AudioCap-LICENSE`](third_party/AudioCap-LICENSE).

---

**Works well with** [Clack](https://github.com/michael-berardi/clack) (the language this CLI is written in) · [Good Night](https://github.com/michael-berardi/goodnight) (macOS screen warmth) · [UltraLink](https://github.com/michael-berardi/ultralink) (macOS menu bar app) · [All projects →](https://github.com/michael-berardi)

Part of [Pareto Cybernetics](https://paretocybernetics.com/projects/ultra-media-remote/): free, private, open-source software.
