# ultra-media-remote

See what is playing on your Mac and control it from the command line, in any app that tells macOS what it is playing.

[Website](https://paretocybernetics.com/projects/ultra-media-remote/) · [Guide](docs/guide.md) · [Releases](https://github.com/michael-berardi/ultra-media-remote/releases) · [Changelog](CHANGELOG.md)

macOS has no official way to ask what any app is playing, which makes a music widget, a status bar or a shortcut hard to build. This tool gives you the title, artist, artwork and position, and lets you play, pause and skip. The answers are JSON, so scripts, agents and other apps can read them.

## Install

You need macOS 14 or newer on Apple silicon.

```sh
curl -fsSL https://github.com/michael-berardi/ultra-media-remote/releases/latest/download/install.sh | sh
```

**One more step.** Apple does not offer a public way to read what is playing. This tool uses a small adapter that you build once from the source code, with CMake and Xcode. Until you add it, the tool reports that nothing is playing. [Add the adapter](docs/guide.md#adapter-setup)

## First use

```sh
ultra-media-remote now
ultra-media-remote play-pause
ultra-media-remote next
ultra-media-remote watch
```

The last command keeps running and prints a line when something changes, including the position. [All commands](docs/guide.md#cli)

## Good to know

- On macOS 15.4 and newer, the adapter must be signed with an Apple Developer ID to see full track details.
- It relies on a private part of macOS, so an update from Apple can break it. It cannot be used in Mac App Store apps.
- Volume control does not work in this version. [Why](docs/guide.md#volume-and-the-direct-path)

## Privacy

- No telemetry. What you listen to stays on your Mac.
- The tool makes no network requests and saves nothing to disk.
- [PRIVACY.md](PRIVACY.md) has the details.

## License

[MIT](LICENSE). It includes [MediaRemoteAdapter](https://github.com/ungive/mediaremote-adapter) by Jonas van den Berg and contributors; see [third-party notices](THIRD_PARTY_NOTICES.md). See also [Contributing](CONTRIBUTING.md) and [Security](SECURITY.md).

Part of [Pareto Cybernetics](https://paretocybernetics.com/projects/ultra-media-remote/).
