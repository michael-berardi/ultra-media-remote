#!/bin/sh
# Builds every file of a release into dist/release: the signed ultra-media-remote-<version>-macos-arm64.tar.gz with the
# MediaRemote adapter, ultra-media-remote-macos-arm64.tar.gz for copies that update from 0.3.0, install.sh and
# SHA256SUMS. Needs CMake. Then it installs from that folder into a throwaway HOME, so a release whose installer does not
# match its archive never gets out. Release only what this script built, and upload the whole folder:
#   scripts/build-release.sh && gh release create v<version> dist/release/*
# Environment: CLACK_BIN, CODESIGN_IDENTITY (default: the Developer ID Application identity in the keychain),
# ALLOW_UNSIGNED=1 (a local trial build, never for a release).
set -eu
cd "$(dirname "$0")/.."
NAME=ultra-media-remote
PACKAGE=.
OUT=dist/release
die() { printf 'build-release: %s\n' "$*" >&2; exit 1; }

[ -z "$(git status --porcelain --untracked-files=no)" ] || die "the working tree has changes; build from a clean checkout"
[ "$(uname -s) $(uname -m)" = "Darwin arm64" ] || die "releases are built on a Mac with Apple silicon"
CLACK="${CLACK_BIN:-$(command -v clack)}" || die "needs clack (or set CLACK_BIN)"
VERSION=$(sed -n 's/^version = "\([0-9.]*\)".*/\1/p' "$PACKAGE/clack.toml" | head -n 1)
[ -n "$VERSION" ] || die "cannot read the version from $PACKAGE/clack.toml"

# Run on the macOS the README names, not only on the builder's. The compiler writes its cache path into the binary,
# so a cache under the home folder would publish the builder's name.
export MACOSX_DEPLOYMENT_TARGET=14.0 CLACK_CACHE_DIR="${CLACK_CACHE_DIR:-/tmp/clack-cache-$NAME}"

WORK=$(mktemp -d "${TMPDIR:-/tmp}/$NAME-release.XXXXXX")
trap 'rm -rf "$WORK"' EXIT
rm -rf "$OUT"; mkdir -p "$OUT" "$WORK/stage"
"$CLACK" test "$PACKAGE"
"$CLACK" build --release -o "$WORK/stage/$NAME" "$PACKAGE"
BIN="$WORK/stage/$NAME"
if [ "${ALLOW_UNSIGNED:-}" != 1 ]; then
  ID="${CODESIGN_IDENTITY:-$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: [^"]*\)".*/\1/p' | head -n 1)}"
  [ -n "$ID" ] || die "no Developer ID Application identity in the keychain; set CODESIGN_IDENTITY"
  codesign --force --options runtime --timestamp --identifier "$NAME" --sign "$ID" "$BIN"
  codesign --verify --strict "$BIN"
fi
got=$("$BIN" --version)
[ "$got" = "$NAME $VERSION" ] || die "the binary reports '$got', clack.toml says $VERSION"
if strings -a "$BIN" | grep -qF "$HOME"; then die "the binary contains the path $HOME"; fi

ARCHIVE="$NAME-$VERSION-macos-arm64.tar.gz"
# The adapter that reads what is playing. macOS 15.4 and newer give full details only to a Developer ID signed one.
sign() { [ "${ALLOW_UNSIGNED:-}" = 1 ] || codesign --force --options runtime --timestamp --sign "$ID" "$@"; }
cmake -S third_party/mediaremote-adapter -B "$WORK/adapter" -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_ARCHITECTURES=arm64 >/dev/null
cmake --build "$WORK/adapter" --target MediaRemoteAdapter --parallel 4 >/dev/null
mkdir "$WORK/stage/mediaremote"
cp -R "$WORK/adapter/MediaRemoteAdapter.framework" "$WORK/stage/mediaremote/"
cp third_party/mediaremote-adapter/bin/mediaremote-adapter.pl "$WORK/stage/mediaremote/"
sign "$WORK/stage/mediaremote/MediaRemoteAdapter.framework"
if strings -a "$WORK/stage/mediaremote/MediaRemoteAdapter.framework/MediaRemoteAdapter" | grep -qF "$HOME"; then die "the adapter contains the path $HOME"; fi
cp LICENSE THIRD_PARTY_NOTICES.md "$WORK/stage/"
COPYFILE_DISABLE=1 tar --no-xattrs -czf "$OUT/$ARCHIVE" -C "$WORK/stage" "$NAME" mediaremote LICENSE THIRD_PARTY_NOTICES.md

# `ultra-media-remote update` of 0.3.0 asks for this name and wants the program inside a signed app bundle.
APP="$WORK/app/$NAME.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/$NAME"
cp -R "$WORK/stage/mediaremote" "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>$NAME</string>
  <key>CFBundleIdentifier</key><string>com.paretocybernetics.ultra-media-remote</string>
  <key>CFBundleExecutable</key><string>$NAME</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundlePackageType</key><string>APPL</string>
</dict></plist>
PLIST
sign "$APP"
[ "${ALLOW_UNSIGNED:-}" = 1 ] || codesign --verify --strict --deep "$APP"
cp LICENSE THIRD_PARTY_NOTICES.md "$WORK/app/"
printf '%s\n' "$VERSION" > "$WORK/app/VERSION"
COPYFILE_DISABLE=1 tar --no-xattrs -czf "$OUT/$NAME-macos-arm64.tar.gz" -C "$WORK/app" "$NAME.app" VERSION LICENSE THIRD_PARTY_NOTICES.md

cp scripts/install.sh "$OUT/install.sh"
( cd "$OUT" && shasum -a 256 *.tar.gz install.sh > SHA256SUMS )

# Every file the README tells people to download must be in this release.
# shellcheck disable=SC2013
for f in $(sed -n 's#.*releases/latest/download/\([A-Za-z0-9._-]*\).*#\1#p' README.md | sort -u); do
  [ -f "$OUT/$f" ] || die "README.md links to $f, which this release does not have"
done

# The installer must install this archive, twice, and refuse a changed one.
trial() { env -i HOME="$WORK/home" TMPDIR="$WORK" PATH=/usr/bin:/bin:/usr/sbin ULTRA_MEDIA_REMOTE_RELEASE_BASE="file://$1" sh "$OUT/install.sh" >"$WORK/log" 2>&1; }
mkdir "$WORK/home" "$WORK/bad"
if ! trial "$PWD/$OUT" || ! trial "$PWD/$OUT"; then cat "$WORK/log" >&2; die "install.sh cannot install this release"; fi
[ "$("$WORK/home/.local/bin/$NAME" --version)" = "$NAME $VERSION" ] || die "install.sh installed another version"
[ -f "$WORK/home/.local/share/$NAME/current/mediaremote/mediaremote-adapter.pl" ] || die "install.sh did not install the adapter"
cp "$OUT"/* "$WORK/bad/"; printf x >> "$WORK/bad/$ARCHIVE"
if trial "$WORK/bad"; then die "install.sh accepted a changed archive"; fi
echo "Release files in $OUT:"; cat "$OUT/SHA256SUMS"
[ "${ALLOW_UNSIGNED:-}" != 1 ] || { echo "UNSIGNED trial build: do not publish it"; exit 0; }
echo "Publish with: gh release create v$VERSION $OUT/*"
