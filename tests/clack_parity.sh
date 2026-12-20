#!/bin/bash
# Run from any directory. No real transport or volume changes: all successful
# sends go to a temporary adapter, not a live player. Build outputs stay out
# of the checkout. To install just the macOS staticlib companion:
#   tests/clack_parity.sh --bridge-only /path/to/ultra-media-remote-clack
set -euo pipefail
cd "$(dirname "$0")/.."
export DO_NOT_TRACK=1 ULTRA_MEDIA_REMOTE_NO_UPDATE_CHECK=1
CLACK=${CLACK:-$HOME/.local/bin/clack}
work=$(mktemp -d "${TMPDIR:-/tmp}/umr-parity.XXXXXXXX")
trap 'rm -rf "$work"' EXIT

build_bridge() {
    local binary=$1 scratch=$work/swiftpm
    local options=()
    if [[ ${ULTRATERM_TEST_SANDBOX:-} == seatbelt ]]; then options+=(--disable-sandbox); fi
    swift build --package-path native/UltraMediaRemote -c release --scratch-path "$scratch" ${options[@]+"${options[@]}"}
    # The sidecar only marshals the public Swift ABI. Argument parsing,
    # adapter preference, units, validation and all JSON schema live in Clack.
    cat >"$work/main.swift" <<'SWIFT'
import UltraMediaRemote
import Foundation

let args = CommandLine.arguments
if args.count != 3 { exit(2) }
switch args[1] {
case "get":
    if let value = umr_now_playing_fetch(1000) {
        defer { umr_free_string(value) }
        print(String(cString: value))
    }
case "caps":
    if umr_transport_available() != 0 {
        var codes = [UInt32](repeating: 0, count: 32)
        let count = umr_transport_supported_commands(&codes, 32)
        print("," + codes.prefix(Int(count)).map { "\($0)," }.joined())
    }
case "volume":
    var level = 0.0
    if umr_output_volume(&level) != 0 { print(level) }
case "set-volume":
    if let n = Double(args[2]), umr_set_output_volume(n) != 0 { print("sent") }
case "seek":
    if let n = Double(args[2]), umr_seek(n) != 0 { print("sent") }
case "send":
    if let n = UInt32(args[2]), umr_transport_send(n) != 0 { print("sent") }
default: exit(2)
}
SWIFT
    swiftc -Osize -I "$scratch/release" -I "$scratch/release/Modules" "$work/main.swift" \
        "$scratch/release/libUltraMediaRemote.a" -framework CoreAudio -o "$work/bridge"
    strip -x "$work/bridge"
    mv "$work/bridge" "$binary.swift-bridge"
}

if [[ ${1:-} == --bridge-only ]]; then
    build_bridge "${2:?provide a path to the Clack executable}"
    exit 0
fi

cl=$work/ultra-media-remote-clack
rs=$work/target/release/ultra-media-remote
export ULTRA_MEDIA_REMOTE_SCRATCH=$work/cargo-swiftpm
export CARGO_TARGET_DIR=$work/target
export TIMEFORMAT='real %3R s'
echo 'Rust release build (fresh Cargo target and SwiftPM scratch):'
time cargo build --release --locked --offline --bin ultra-media-remote
echo 'Clack release build (cache disabled):'
time "$CLACK" build --no-cache --release -o "$cl" .
echo 'Clack release build (normal cache):'
time "$CLACK" build --release -o "$cl" .
if [[ $(uname) == Darwin ]]; then
    echo 'Optional Swift staticlib bridge build (fresh SwiftPM scratch):'
    time build_bridge "$cl"
fi
"$CLACK" test .
echo 'Build storage in KiB (temporary build dirs, existing repo target, port files; shared caches excluded):'
for path in "$work/target" "$work/cargo-swiftpm" "$work/swiftpm" target clack.toml src/main.cl tests/clack_parity.sh; do
    if [[ -e $path ]]; then du -sk "$path"; fi
done
for file in "$rs" "$cl" "$cl.swift-bridge"; do
    [[ -f $file ]] || continue
    cp "$file" "$file.stripped"
    strip "$file.stripped"
    printf 'Stripped bytes: %d %s\n' "$(wc -c <"$file.stripped")" "${file##*/}"
done

export ULTRA_MEDIA_REMOTE_ADAPTER_DIR="$work/fixture adapter"
mkdir -p "$ULTRA_MEDIA_REMOTE_ADAPTER_DIR/MediaRemoteAdapter.framework"
cat > "$ULTRA_MEDIA_REMOTE_ADAPTER_DIR/mediaremote-adapter.pl" <<'PERL'
use strict;
use warnings;
my ($framework, $action, $value) = @ARGV;
die unless -d $framework;
if ($action eq 'get' && $value eq '--now') { print $ENV{UMR_SAMPLE}; exit 0; }
open(my $log, '>>', $ENV{UMR_LOG}) or die;
print $log "$action $value\n";
close $log;
PERL
export UMR_LOG=$work/log
python3 - "$rs" "$cl" <<'PY'
import json, os, pathlib, subprocess, sys
rust, clack = sys.argv[1:]
log = pathlib.Path(os.environ['UMR_LOG'])
def run(binary, *args):
    log.write_text('')
    p = subprocess.run([binary,*args], capture_output=True, text=True, timeout=10)
    out = p.stdout
    if out.startswith('{'): out = json.loads(out)
    return p.returncode, out, p.stderr, log.read_text()

def compare(*args):
    a, b = run(rust,*args), run(clack,*args)
    assert a == b, (args,a,b)
    print('PASS',*args)
    return a

for argv in [(),('bogus',),('-V',),('--version',),('now','extra'),('seek',),('seek','bad'),('seek','NaN'),('seek','inf'),('seek','-1'),('seek','1e15'),('volume','-1'),('volume','2'),('volume','1','2')]:
    compare(*argv)
for binary in [rust,clack]:
    for name in ['help','--help','-h']:
        result = run(binary,name)
        assert result[0] == 0 and 'Usage:' in result[1] and 'seek' in result[1]
for sample in [dict(title=' Song 🎵 ',artist='A "B"',applicationName='Music',duration=240,elapsedTimeNow=1.25,playing=False,mediaType=2,processIdentifier=17,uniqueIdentifier='https://youtu.be/dQw4w9WgXcQ',artworkData='QUJD',artworkMimeType='image/jpeg'),dict(artist='Y',playbackRate=1.0,duration=-1,processIdentifier=0,supportsIsLiked=True)]:
    os.environ['UMR_SAMPLE']=json.dumps(sample,ensure_ascii=False)
    item=compare('now')
    assert item[1]['artist']==sample['artist'] and run(clack,'--json','now-playing')==item
assert all(compare('caps')[1].values())
compare('volume')
combined=compare('snapshot')
assert run(clack,'status','--json')==combined
# The fake adapter accepts every send. Remove the native fallback from the
# Clack test executable before the transport tests as an extra precaution.
bridge = pathlib.Path(clack+'.swift-bridge')
if bridge.exists(): bridge.unlink()
for command,code in [('play-pause',2),('next',4),('previous',5)]:
    assert compare(command)[3]==f'send {code}\n'
assert compare('seek','1.25')[3]=='seek 1250000\n'
for command,code in [('play',0),('pause',1),('toggle',2)]:
    assert run(clack,command,'--json')==(0,dict(command=command,sent=True),'',f'send {code}\n')
print('PASS Clack aliases and --json')
PY
