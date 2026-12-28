# ultra-media-remote guide

The details behind the [README](../README.md). New versions are covered in [Updates](updates.md).

## Install

macOS 14+ on Apple silicon:

```sh
curl -fsSL https://github.com/michael-berardi/ultra-media-remote/releases/latest/download/install.sh | sh
```

The installer checks the archive's SHA-256, puts the release in
`~/.local/share/ultra-media-remote` and the command in `~/.local/bin`, without
sudo. Run it again to update; to remove, delete those two.

By hand: download `ultra-media-remote-<version>-macos-arm64.tar.gz` and
`SHA256SUMS` from the [latest release](https://github.com/michael-berardi/ultra-media-remote/releases/latest),
then run this in the download folder:

```sh
shasum -a 256 --ignore-missing -c SHA256SUMS
tar -xzf ultra-media-remote-*-macos-arm64.tar.gz
mkdir -p ~/.local/bin && mv ultra-media-remote mediaremote ~/.local/bin/
ultra-media-remote --version
```

The archive holds the program and the `mediaremote` folder, with the adapter
that reads what is playing. Keep the two next to each other. Both are Developer
ID signed (not notarized). Put `~/.local/bin` on your `PATH`.

### Build from source

Needs [Clack 0.10.10](https://github.com/michael-berardi/clack) and the Xcode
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

## Adapter setup

The download includes the adapter, so you need this section only when you build from source.
Without an adapter, `now` prints `null`.

The vendored [MediaRemoteAdapter](../third_party/mediaremote-adapter) is launched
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
`<binary>.swift-bridge`. Its Swift source is not part of this version, so the
helper cannot be built from this checkout.

Without it, `volume` prints `{"volume":null}`, setting the volume reports
`"sent":false`, and the adapter is the only source of metadata.

## Limits

- `snapshot` combines metadata, transport capabilities and volume. These are
  separate queries, not an atomic snapshot.
- With a staged adapter, `caps` reports every transport flag as available
  without asking the player. Delivery can still fail.
- `seek` takes an absolute position in seconds. `volume` uses the default
  CoreAudio output device with values in `[0, 1]`; devices without a scalar
  control report `null`.
- `watch` polls twice a second and prints a line when anything in it changes,
  including the playback position.
- YouTube IDs are taken from explicit metadata identifiers. External
  video-window capture is not provided.
- MediaRemote is a private Apple framework, not a Mac App Store API. Its
  symbols and entitlement rules can change with any macOS update, so a loaded
  adapter does not promise a usable media session.

Releases up to [v0.3.0](https://github.com/michael-berardi/ultra-media-remote/tree/v0.3.0)
were also a Rust library with the same Swift bridge. That library is not part
of this checkout; pin that tag if you depend on it.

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

See [CONTRIBUTING.md](../CONTRIBUTING.md) and [SECURITY.md](../SECURITY.md).
