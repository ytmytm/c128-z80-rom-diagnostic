#!/bin/sh
# Build a host-specific Pasmo in the calling ROM project's tools directory.
set -eu
target=$1
mkdir -p "$(dirname "$target")"
work=$(mktemp -d "$(dirname "$target")/bootstrap.XXXXXX")
trap 'rm -rf "$work"' EXIT
printf ' org 0\n db 1\n' > "$work/probe.asm"

verify() {
    python3 -c 'import hashlib, pathlib, sys
sys.exit(hashlib.sha256(pathlib.Path(sys.argv[1]).read_bytes()).hexdigest() != sys.argv[2])' "$1" "$2"
}

try_deb() {
    deb=tools/pasmo.deb
    if [ ! -f "$deb" ]; then
        deb=$work/pasmo.deb
        curl -fL https://archive.ubuntu.com/ubuntu/pool/universe/p/pasmo/pasmo_0.5.3-7_amd64.deb -o "$deb" || return 1
    fi
    verify "$deb" 65cf087453ce49c7d360255ac82cdb5555ed6059227497b02c3b5fc3289d2751 &&
        dpkg-deb -x "$deb" "$work/pkg" &&
        "$work/pkg/usr/bin/pasmo" --bin "$work/probe.asm" "$work/probe.bin" &&
        mv "$work/pkg/usr/bin/pasmo" "$target"
}

if [ "$(uname -s)-$(uname -m)" = Linux-x86_64 ] && command -v dpkg-deb >/dev/null && try_deb; then
    exit 0
fi

echo "Building native Pasmo 0.5.3 from source" >&2
curl -fL https://deb.debian.org/debian/pool/main/p/pasmo/pasmo_0.5.3.orig.tar.gz -o "$work/source.tar.gz"
verify "$work/source.tar.gz" db3c41cac16df5966fcca4719bb218af78224de13785b222d1d8e292fc87f1eb
tar -xzf "$work/source.tar.gz" -C "$work"
(cd "$work/pasmo-0.5.3" && ./configure && make pasmo)
"$work/pasmo-0.5.3/pasmo" --bin "$work/probe.asm" "$work/probe.bin"
mv "$work/pasmo-0.5.3/pasmo" "$target"
