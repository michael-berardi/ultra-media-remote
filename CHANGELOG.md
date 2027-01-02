# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.4.16] - 2027-01-02

### Changed

- Rebuilt on Clack 0.12.0. The commands work as before.

## [0.4.15] - 2027-01-02

### Changed

- Rebuilt on Clack 0.11.0. The commands work as before.

## [0.4.14] - 2027-01-01

### Changed

- Rebuilt on Clack 0.10.13 (fixing borrowed-view use-after-free in `splitn`/`rsplitn` and view-returning calls). The commands work as before.

## [0.4.13] - 2026-12-29

### Changed

- Rebuilt on Clack 0.10.12. The commands work as before.

## [0.4.12] - 2026-12-29

### Changed

- Rebuilt on Clack 0.10.11. The commands work as before.

## [0.4.11] - 2026-12-28

### Changed

- Rebuilt on Clack 0.10.10. The commands work as before.

## [0.4.10] - 2026-12-25

### Changed

- Rebuilt on Clack 0.10.0. The commands work as before.

## [0.4.9] - 2026-12-25

### Changed

- Rebuilt on Clack 0.9.0. The commands work as before.

## [0.4.8] - 2026-12-23

### Changed

- Rebuilt on Clack 0.6.0. The commands and their output are the same.

## [0.4.7] - 2026-12-22

### Fixed

- The download includes the MediaRemote adapter again, signed with a Developer ID, so `now` and `watch` report what is
  playing right after the install. Since 0.4.0 you had to build it yourself.
- Copies of 0.3.0 can update again: this release has the file they ask for.

## [0.4.6] - 2026-12-22

### Changed

- Rebuilt on Clack 0.5.3. The commands and their output are the same.

## [0.4.5] - 2026-12-21

### Fixed

- The install command in the README works again: the releases since 0.4.0 had no usable `install.sh`.
  `scripts/build-release.sh` now installs from the finished release folder before it can be published.
- The binary runs on macOS 14 and later (0.4.4 was built for macOS 27 only), is signed with a Developer ID,
  and holds no path of the build machine.

## [0.3.0] - 2026-11-27

### Added

- A signed macOS arm64 `ultra-media-remote` CLI with `now`, `snapshot`, `caps`,
  `play-pause`, `next`, `previous`, `seek`, `volume`, `watch`, `--version` and
  `--help`. Every command emits JSON, with no new dependencies.
- `scripts/install.sh`: a one-line installer that verifies SHA-256 checksums,
  installs into `~/.local/share/ultra-media-remote/<version>` with a shim in
  `~/.local/bin` that runs the `current` release, refuses foreign files,
  keeps one earlier release and supports version/base/directory environment
  overrides. Non-macOS hosts get a clear error.
- `scripts/build-release.sh`: builds a Developer ID signed, notarized and
  stapled CLI app bundle with the hardened-runtime MediaRemoteAdapter
  framework, and produces a tarball plus `install.sh` and `SHA256SUMS`.
- Update notices for the CLI (update contract v1, `docs/updates.md`): at most
  one anonymous check a day of the public release record, after a command on a
  terminal only, never in CI, agent shells or piped use; off with
  `ULTRA_MEDIA_REMOTE_NO_UPDATE_CHECK=1` or `update --notify off`.
  `ultra-media-remote update` installs a checksum-verified release with one
  link switch and keeps the previous one for `update --rollback`; `--check`
  (exit 0/10/1), `--skip` and opt-in `--auto on|off|status`. One 0600 state
  file; the auto-install log is capped at 256 KiB. The library itself still
  makes no network requests.
- `PRIVACY.md` with what the library and CLI send, store and how to remove it;
  a short README Privacy section links to it.
- Offline regression tests that fail if analytics/telemetry packages, network
  clients, or third-party CDN assets enter the library, that keep the README
  Privacy section short with its details in `PRIVACY.md`, and that check the
  version stays aligned across manifest, lockfile, and README.
- Adapter discovery now also checks `lib/mediaremote` next to (or one level
  above) the executable, the layout used by the installer.
- Installer and update tests that run against local release folders, including
  the real release assets via `ULTRA_MEDIA_REMOTE_TEST_RELEASE_DIR`.

### Changed

- Version 0.3.0; the library API is unchanged.
- The nested `swift build` now sets `DO_NOT_TRACK=1` for the child toolchain
  process.
- Removed third-party badge images from the README so reading the docs does not
  request remote images.

## [0.2.7] - 2026-11-07

### Fixed

- Run the build script's sandbox and Swift scratch-directory regression tests with `cargo test`.

## [0.2.6] - 2026-11-07

### Fixed

- `build.rs` adds `--disable-sandbox` to the nested `swift build` only when the hermetic test launcher marks its child with `ULTRATERM_TEST_SANDBOX=seatbelt`. A SwiftPM sandbox nested under that launcher failed with `sandbox_apply` EPERM. Normal builds keep SwiftPM's sandbox; the launcher's own profile is unchanged.

## [0.2.5] - 2026-11-02

### Fixed

- `build.rs` honours `ULTRA_MEDIA_REMOTE_SCRATCH` as the SwiftPM scratch root, so a build that shares a checkout with another path no longer reuses a stale module cache. The default stays `native/UltraMediaRemote/.build-cargo`. Covered by unit tests on the scratch helper.

## [0.2.4] - 2026-10-16

### Changed

- Publisher renamed to Pareto Cybernetics in the crate metadata, licence and dispatch queue labels (`com.paretocybernetics.ultramediaremote.*`); the crate now lists its repository and homepage.

### Fixed

- The install example in the README is valid TOML.

## [0.2.3] - 2026-09-11

### Added

- MediaRemote unique/content identifiers and media type propagation, plus strict YouTube video-ID extraction for consumers that render confirmed video sessions.
- Capability-gated like and dislike state plus MediaRemote transport commands
  for players that explicitly advertise rating support.
- Owning application names in media snapshots.

### Fixed

- Conflicting video identifiers are rejected rather than selecting an ambiguous video.
- Rating capabilities require a deliverable transport command.

External video-window frame capture remains unavailable; consumers should use confirmed media identifiers instead.


## [0.2.0] - 2026-08-24

### Added

- Reusable `MediaSnapshot` feed combining Now Playing metadata, transport capabilities, and default-output volume.
- Public CoreAudio default-output volume read and normalized write controls.
- Non-prompting Screen Recording preflight, explicit user-action permission request, and hard start guard for the optional 11-band spectrum feed.
- Adapter-first absolute timeline seeking with direct runtime fallback.
- CoreAudio global-output spectrum startup for hosts migrating durable prior user consent.

### Fixed

- Direct transport fallback now runs when a staged adapter rejects delivery.
- Swift build products are isolated by Cargo feature set so default and spectrum builds cannot overwrite each other.

## [0.1.0] - 2026-08-24

### Added

- Runtime-only MediaRemote bridge using `dlopen` and `dlsym`, with graceful unavailable behavior on unsupported systems and non-macOS targets.
- Now Playing snapshots with title, artist, album, owning application identifiers, playback timing and state, plus bounded `image/` artwork data URLs.
- Media transport capability discovery and typed play/pause, previous, and next delivery.
- Poll-based subscription API with automatic unsubscription on drop.
- Adapter-first metadata fetch through the bundled BSD-3-Clause MediaRemoteAdapter, with direct MediaRemote fallback.
- `ULTRA_MEDIA_REMOTE_ADAPTER_DIR` override plus adjacent-binary and app-resource discovery for staged adapter files.
- Modern macOS 15.4+ metadata support when `MediaRemoteAdapter.framework` carries a valid Developer ID signature; ad-hoc-signed frameworks return empty sessions.
- Twelve Rust tests covering command mapping, capability resolution, metadata parsing, artwork bounds and MIME validation, adapter behavior, and subscriptions.
