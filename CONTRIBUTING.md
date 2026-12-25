# Contributing to ultra-media-remote

Bug reports, focused fixes and documentation improvements are welcome.

## Before you start

- Search [existing issues](https://github.com/michael-berardi/ultra-media-remote/issues) first.
- For anything larger than a small fix, open an issue describing the problem
  and the change you have in mind, so the approach can be agreed before you
  spend time on it.
- Report security problems privately as described in [SECURITY.md](SECURITY.md).

## Making a change

1. Fork the repository and create a branch from `main`.
2. Keep the change focused on one problem. Unrelated refactors make review slower.
3. Add or update tests for behavior you change.
4. Update the README and any affected docs in the same pull request.
5. Run the checks below and make sure they pass.

```sh
clack test .
clack verify .
clack build --release
ULTRA_MEDIA_REMOTE_REFERENCE=/path/to/released/ultra-media-remote tests/clack_parity.sh
```

`ULTRA_MEDIA_REMOTE_REFERENCE` is the program of the last release: unpack it from
the latest release archive. The script compares it with this checkout, needs
Python 3, and never controls a real player.

The tool targets macOS only.

## Releases

Run `scripts/build-release.sh` from a clean checkout on a Mac with Apple silicon,
then `gh release create v<version> dist/release/*`. The script builds and signs
the archive, adds `install.sh` and `SHA256SUMS`, and installs from the result as
a test. Always upload the whole folder: the README's install command downloads
`install.sh` from the latest release.

## Pull requests

Describe what changed and why, how you tested it, and anything a reviewer
should look at closely. Never include credentials, personal data, private
paths or real user content in code, fixtures, issues or screenshots.

By contributing you agree that your contribution is licensed under the
project's [MIT License](LICENSE).
