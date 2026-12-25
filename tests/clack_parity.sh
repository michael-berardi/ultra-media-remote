#!/bin/bash
# Compares this checkout with the program of the last release. Run from any directory:
#   ULTRA_MEDIA_REMOTE_REFERENCE=/path/to/ultra-media-remote tests/clack_parity.sh
# ULTRA_MEDIA_REMOTE_REFERENCE is the program of the last release (required). CLACK overrides the compiler.
# No real transport or volume changes: all successful sends go to a temporary adapter, not a live player,
# and both programs are copied into empty folders so that no helper beside them is used.
# Build outputs stay out of the checkout.
set -euo pipefail
: "${ULTRA_MEDIA_REMOTE_REFERENCE:?set ULTRA_MEDIA_REMOTE_REFERENCE to the program of the last release}"
[[ -f $ULTRA_MEDIA_REMOTE_REFERENCE && -x $ULTRA_MEDIA_REMOTE_REFERENCE ]] || { echo "ULTRA_MEDIA_REMOTE_REFERENCE is not a program: $ULTRA_MEDIA_REMOTE_REFERENCE" >&2; exit 1; }
reference_dir=$(cd "$(dirname "$ULTRA_MEDIA_REMOTE_REFERENCE")" && pwd)
reference_name=$(basename "$ULTRA_MEDIA_REMOTE_REFERENCE")
cd "$(dirname "$0")/.."
export DO_NOT_TRACK=1 ULTRA_MEDIA_REMOTE_NO_UPDATE_CHECK=1
CLACK=${CLACK:-$HOME/.local/bin/clack}
work=$(mktemp -d "${TMPDIR:-/tmp}/umr-parity.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir "$work/reference" "$work/built"
rs=$work/reference/ultra-media-remote
cl=$work/built/ultra-media-remote
cp "$reference_dir/$reference_name" "$rs"
"$CLACK" build --release -o "$cl" .
"$CLACK" test .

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
reference, clack = sys.argv[1:]
log = pathlib.Path(os.environ['UMR_LOG'])
version = next(l.split('"')[1] for l in open('clack.toml') if l.startswith('version'))
def run(binary, *args):
    log.write_text('')
    p = subprocess.run([binary,*args], capture_output=True, text=True, timeout=10)
    out = p.stdout
    if out.startswith('{'): out = json.loads(out)
    return p.returncode, out, p.stderr, log.read_text()

def compare(*args):
    a, b = run(reference,*args), run(clack,*args)
    expected = a
    if args in (('-V',),('--version',)):
        expected = (a[0], 'ultra-media-remote %s\n' % version, a[2], a[3])
    assert b == expected, (args,a,b)
    print('PASS',*args)
    return a

for argv in [(),('bogus',),('-V',),('--version',),('now','extra'),('seek',),('seek','bad'),('seek','NaN'),('seek','inf'),('seek','-1'),('seek','1e15'),('volume','-1'),('volume','2'),('volume','1','2')]:
    compare(*argv)
for binary in [reference,clack]:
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
# The fake adapter accepts every send; neither folder has a native helper.
for command,code in [('play-pause',2),('next',4),('previous',5)]:
    assert compare(command)[3]==f'send {code}\n'
assert compare('seek','1.25')[3]=='seek 1250000\n'
for command,code in [('play',0),('pause',1),('toggle',2)]:
    assert run(clack,command,'--json')==(0,dict(command=command,sent=True),'',f'send {code}\n')
print('PASS Clack aliases and --json')
PY
