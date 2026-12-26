# ultra-media-remote

One command for whatever’s playing on your Mac. Control playback, get track details and stream changes as JSON.

**Any app that reports to macOS Now Playing, in one download of about 150 KB.**

[Website](https://paretocybernetics.com/projects/ultra-media-remote/) · [Guide](docs/guide.md) · [Releases](https://github.com/michael-berardi/ultra-media-remote/releases) · [Changelog](CHANGELOG.md)

## Why ultra-media-remote

macOS has no public way to ask what another app is playing, which stalls music widgets, status bars and shortcuts. This tool answers it.

- **One interface for players.** Title, artist, artwork and position, without a separate integration for each app.
- **Built for pipes.** Every command prints JSON on stdout and diagnostics on stderr.
- **Events, not polling code.** Watch mode prints a line each time Now Playing changes.
- **Adapter included.** The signed MediaRemoteAdapter ships in the download, so there is nothing extra to set up.

## Install

You need macOS 14 or newer on Apple silicon.

```sh
curl -fsSL https://github.com/michael-berardi/ultra-media-remote/releases/latest/download/install.sh | sh
```

Run the same line again to update.

## First use

```sh
ultra-media-remote now
ultra-media-remote play-pause
ultra-media-remote next
ultra-media-remote watch
```

The first command prints the current track as JSON, or null when nothing is playing. The last one keeps running and reports changes.

## What you can do

- Play, pause, skip or seek from a shell script or a keyboard shortcut.
- Feed a status bar or desktop widget with the current track.
- Let a coding agent check and control playback.
- Ask what transport controls the current player supports.

[All commands](docs/guide.md#cli)

## Compatibility and limitations

The tool relies on a private part of macOS, so an Apple update can break it, and it cannot be used in Mac App Store apps. The binaries are Developer ID signed but not notarized. Volume control does not work in this version; [here is why](docs/guide.md#volume-and-the-direct-path).

## Privacy

- No telemetry. What you listen to stays on your Mac.
- The tool makes no network requests and saves nothing to disk while it runs.
- The installer downloads the release from GitHub when you run it.
- [PRIVACY.md](PRIVACY.md) has the details.

## License

[MIT](LICENSE). It includes [MediaRemoteAdapter](https://github.com/ungive/mediaremote-adapter) by Jonas van den Berg and contributors; see [third-party notices](THIRD_PARTY_NOTICES.md). See also [Contributing](CONTRIBUTING.md) and [Security](SECURITY.md).

Part of [Pareto Cybernetics](https://paretocybernetics.com/projects/ultra-media-remote/).
