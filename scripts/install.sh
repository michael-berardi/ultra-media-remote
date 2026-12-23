#!/bin/sh
# ultra-media-remote installer for macOS on Apple silicon:
#   curl -fsSL https://github.com/michael-berardi/ultra-media-remote/releases/latest/download/install.sh | sh
# Finds the release archive in SHA256SUMS, checks its SHA-256 before anything is installed, installs into
# ~/.local/share/ultra-media-remote/<version> and puts a shim in ~/.local/bin. No sudo, no shell-profile edits.
# Refuses to replace a file it did not install. Re-running upgrades in place, keeps the release it replaced
# and carries over the MediaRemote adapter you staged beside the old one (README, "Adapter setup").
#
# Environment: ULTRA_MEDIA_REMOTE_HOME (default ~/.local/share/ultra-media-remote),
# ULTRA_MEDIA_REMOTE_BIN_DIR (default ~/.local/bin), ULTRA_MEDIA_REMOTE_VERSION
# (default: latest), ULTRA_MEDIA_REMOTE_RELEASE_BASE (download base URL, used by tests).
set -eu

REPO="https://github.com/michael-berardi/ultra-media-remote"
MARKER=".ultra-media-remote-install"
SHIM_MARKER="# ultra-media-remote installer shim"
HOME_DIR="${ULTRA_MEDIA_REMOTE_HOME:-$HOME/.local/share/ultra-media-remote}"
case "$HOME_DIR" in /*) ;; *) HOME_DIR="$(pwd)/$HOME_DIR" ;; esac
case "$HOME_DIR" in *[\"\$\`\\]*) printf 'ultra-media-remote install: the install folder path may not contain quotes, $, backticks or backslashes\n' >&2; exit 1 ;; esac
BIN_DIR="${ULTRA_MEDIA_REMOTE_BIN_DIR:-$HOME/.local/bin}"
case "$BIN_DIR" in /*) ;; *) BIN_DIR="$(pwd)/$BIN_DIR" ;; esac
if [ -n "${ULTRA_MEDIA_REMOTE_RELEASE_BASE:-}" ]; then BASE="$ULTRA_MEDIA_REMOTE_RELEASE_BASE"
elif [ -n "${ULTRA_MEDIA_REMOTE_VERSION:-}" ]; then BASE="$REPO/releases/download/v${ULTRA_MEDIA_REMOTE_VERSION#v}"
else BASE="$REPO/releases/latest/download"; fi

say() { printf '%s\n' "$*"; }
die() { printf 'ultra-media-remote install: %s\n' "$*" >&2; exit 1; }

if command -v curl >/dev/null 2>&1; then fetch() { curl -fsSL --retry 3 -o "$2" "$1" || die "download failed: $1; nothing was installed"; }
elif command -v wget >/dev/null 2>&1; then fetch() { wget -q -O "$2" "$1" || die "download failed: $1; nothing was installed"; }
else die "needs curl or wget"; fi
command -v tar >/dev/null 2>&1 || die "needs tar"
if command -v sha256sum >/dev/null 2>&1; then sha256() { sha256sum "$1" | cut -d' ' -f1; }
elif command -v shasum >/dev/null 2>&1; then sha256() { shasum -a 256 "$1" | cut -d' ' -f1; }
else die "needs sha256sum or shasum"; fi

# make_tmp <name> [stage-path...]: the download folder. It and the stage paths are removed however the script ends.
make_tmp() {
  TMP=$(mktemp -d "${TMPDIR:-/tmp}/$1-install.XXXXXX") || die "cannot create a temporary folder"
  STAGE1="${2:-$TMP}"; STAGE2="${3:-$TMP}"
  trap 'rm -rf "$TMP" "$STAGE1" "$STAGE2"' EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
}

# The platform part of the archive names: macos-arm64, linux-x86_64, ...
platform() {
  os=$(uname -s); arch=$(uname -m)
  case "$os" in
    Darwin) os=macos
      # A shell under Rosetta reports x86_64 on Apple silicon.
      if [ "$(sysctl -n hw.optional.arm64 2>/dev/null || echo 0)" = 1 ]; then arch=arm64; fi ;;
    Linux) os=linux ;;
  esac
  case "$arch" in aarch64) arch=arm64 ;; amd64) arch=x86_64 ;; esac
  PLATFORM="$os-$arch"
}

# expect <file> <name>: the file's SHA-256 must equal the line for <name> in SHA256SUMS.
expect() {
  want=$(awk -v n="$2" '{ f=$2; sub(/^\*/, "", f); if (f == n) { print tolower($1); exit } }' "$TMP/SHA256SUMS")
  case "$want" in *[!0-9a-f]*) want="" ;; esac
  [ "${#want}" = 64 ] || die "no valid checksum for $2 in SHA256SUMS; nothing was installed"
  got=$(sha256 "$1")
  [ "$got" = "$want" ] || die "checksum mismatch for $2; nothing was installed (expected $want, got $got)"
}

# get_archive <name>: find <name>-<version>-<platform>.tar.gz in SHA256SUMS, download, check and unpack it in $TMP/x.
get_archive() {
  platform
  say "Downloading $1 for $PLATFORM..."
  fetch "$BASE/SHA256SUMS" "$TMP/SHA256SUMS"
  ASSET=$(awk -v p="$1-" -v s="-$PLATFORM.tar.gz" '
    { f=$2; sub(/^\*/, "", f); n=length(f)-length(p)-length(s)
      if (n > 0 && index(f, p) == 1 && substr(f, length(p)+n+1) == s) {
        v=substr(f, length(p)+1, n)
        if (v ~ /^[0-9]+\.[0-9]+\.[0-9]+$/) { print f; exit } } }' "$TMP/SHA256SUMS")
  if [ -z "$ASSET" ]; then
    has=$(awk '{ f=$2; sub(/^\*/, "", f); if (f ~ /\.(tar\.gz|zip)$/) printf "%s%s", (c++ ? ", " : ""), f }' "$TMP/SHA256SUMS")
    die "this release has no build for $PLATFORM (SHA256SUMS lists: ${has:-no archive}); build from source: $REPO. Nothing was installed"
  fi
  VERSION=${ASSET#"$1-"}; VERSION=${VERSION%"-$PLATFORM.tar.gz"}
  # Stay on this version even if a newer release appears between the two downloads.
  case "$BASE" in */releases/latest/download) BASE="$REPO/releases/download/v$VERSION" ;; esac
  fetch "$BASE/$ASSET" "$TMP/$ASSET"
  expect "$TMP/$ASSET" "$ASSET"
  mkdir "$TMP/x"
  tar -xzf "$TMP/$ASSET" -C "$TMP/x" || die "cannot unpack $ASSET; nothing was installed"
}

# tool_copy <file> <command>: true when nothing is there, or a plain copy of the tool itself (`<command> <version>`).
tool_copy() {
  if [ ! -e "$1" ] && [ ! -L "$1" ]; then return 0; fi
  if [ -L "$1" ] || [ ! -f "$1" ] || [ ! -x "$1" ]; then return 1; fi
  case "$("$1" --version 2>/dev/null </dev/null || true)" in "$2 "[0-9]*.[0-9]*.[0-9]*) return 0 ;; esac
  return 1
}

path_hint() {
  case ":${PATH:-}:" in *":$BIN_DIR:"*) ;; *) say "Add $BIN_DIR to your PATH:  export PATH=\"$BIN_DIR:\$PATH\"" ;; esac
}

# swap_link <target> <link>: rename a fresh link over the old one.
swap_link() {
  rm -f "$2.tmp.$$"
  ln -s "$1" "$2.tmp.$$" || die "cannot create a link in $(dirname "$2")"
  if mv -fT "$2.tmp.$$" "$2" 2>/dev/null || mv -fh "$2.tmp.$$" "$2" 2>/dev/null; then return 0; fi
  if rm -f "$2" && mv "$2.tmp.$$" "$2"; then return 0; fi
  rm -f "$2.tmp.$$"; die "cannot update the link $2"
}

own_shim() { [ -f "$1" ] && [ ! -L "$1" ] && grep -qF "$SHIM_MARKER" "$1" 2>/dev/null; }

# carry_adapter <old-binary-folder>: copy the optional Swift helper staged there into $STAGE, and the adapter when the
# release has none.
carry_adapter() {
  for a in "$1/mediaremote" "$1/lib/mediaremote" "$1/../Resources/mediaremote"; do
    [ ! -d "$STAGE/mediaremote" ] || break
    if [ -f "$a/mediaremote-adapter.pl" ] && [ -d "$a/MediaRemoteAdapter.framework" ]; then
      cp -R "$a" "$STAGE/mediaremote" || die "cannot copy the adapter from $a; nothing was changed"
      say "Kept the MediaRemote adapter from $a."
    fi
  done
  if [ -f "$1/ultra-media-remote.swift-bridge" ]; then
    cp "$1/ultra-media-remote.swift-bridge" "$STAGE/" || die "cannot copy the Swift helper from $1; nothing was changed"
  fi
}

main() {
  SHIM="$BIN_DIR/ultra-media-remote"
  STAGE="$HOME_DIR/.stage.$$"
  make_tmp ultra-media-remote "$STAGE" "$SHIM.tmp.$$"
  get_archive ultra-media-remote

  BIN="$TMP/x/ultra-media-remote"
  [ -f "$BIN" ] || die "$ASSET has no ultra-media-remote binary inside; nothing was installed"
  chmod 755 "$BIN"
  got=$("$BIN" --version 2>&1 </dev/null) || die "the downloaded binary does not run on this machine: $got; nothing was installed"
  [ "$got" = "ultra-media-remote $VERSION" ] || die "the downloaded binary reports '$got', not ultra-media-remote $VERSION; nothing was installed"

  # Refuse before changing anything that is not ours.
  REL="$HOME_DIR/$VERSION"
  CURRENT="$HOME_DIR/current"
  if [ -e "$REL" ] && [ ! -f "$REL/$MARKER" ]; then die "$REL was not made by this installer; nothing was installed"; fi
  if [ -e "$CURRENT" ] && [ ! -L "$CURRENT" ]; then die "$CURRENT is not an installer link; nothing was installed"; fi
  own_shim "$SHIM" || tool_copy "$SHIM" ultra-media-remote ||
    die "$SHIM is not a copy of ultra-media-remote, so it was left alone and nothing was installed; move it away or set ULTRA_MEDIA_REMOTE_BIN_DIR"

  if [ ! -d "$HOME_DIR" ]; then
    mkdir -p "$HOME_DIR" || die "cannot create $HOME_DIR"
    chmod 700 "$HOME_DIR" 2>/dev/null || true
  fi
  mkdir -p "$BIN_DIR" || die "cannot create $BIN_DIR"
  PREV=$(readlink "$CURRENT" 2>/dev/null || true)
  mkdir "$STAGE"
  cp "$BIN" "$STAGE/ultra-media-remote" || die "cannot write to $HOME_DIR"
  if [ -d "$TMP/x/mediaremote" ]; then cp -R "$TMP/x/mediaremote" "$STAGE/mediaremote" || die "cannot write to $HOME_DIR"; fi
  printf 'installer=%s\nversion=%s\n' "$ASSET" "$VERSION" > "$STAGE/$MARKER"
  if [ -d "$REL" ]; then
    # Same version again: replace the binary with one rename; an adapter already beside it stays.
    mv -f "$STAGE/ultra-media-remote" "$REL/ultra-media-remote" || die "cannot write $REL"
    if [ -d "$STAGE/mediaremote" ] && [ ! -d "$REL/mediaremote" ]; then mv "$STAGE/mediaremote" "$REL/mediaremote" || die "cannot write $REL"; fi
  else
    # 0.3.0 kept the binary and its adapter in an app bundle; later releases are one binary.
    if [ -d "$PREV/ultra-media-remote.app/Contents/MacOS" ]; then carry_adapter "$PREV/ultra-media-remote.app/Contents/MacOS"
    elif [ -d "$PREV" ]; then carry_adapter "$PREV"
    elif [ -f "$SHIM" ]; then carry_adapter "$BIN_DIR"; fi
    mv "$STAGE" "$REL" || die "cannot write $REL"
  fi
  swap_link "$REL" "$CURRENT"
  cat > "$SHIM.tmp.$$" <<WRAP
#!/bin/sh
$SHIM_MARKER
exec "$CURRENT/ultra-media-remote" "\$@"
WRAP
  chmod 755 "$SHIM.tmp.$$"
  mv -f "$SHIM.tmp.$$" "$SHIM" || die "cannot write $SHIM"

  got=$("$SHIM" --version 2>&1 </dev/null) || die "the installed command does not run: $got"
  # Keep this release and the one it replaced; remove older folders this installer made.
  for old in "$HOME_DIR"/[0-9]*; do
    [ -f "$old/$MARKER" ] || continue
    case "$old" in "$REL"|"$PREV") ;; *) rm -rf "$old" ;; esac
  done
  say "$got installed ($SHIM)."
  path_hint
  [ -d "$REL/mediaremote" ] || say "Now Playing data needs the adapter in $REL/mediaremote: $REPO#adapter-setup"
}

main "$@"
