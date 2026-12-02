#!/bin/sh
# Build the pinned, unmodified VICE release used by the ROM tests.
set -eu
root=$(pwd)
source_dir=$root/tools/vice-source
archive=$source_dir/vice-3.8.tar.gz
mkdir -p "$source_dir"
if [ ! -f "$archive" ]; then
    curl -fL --retry 3 https://downloads.sourceforge.net/project/vice-emu/releases/vice-3.8.tar.gz -o "$archive"
fi
python3 -c 'import hashlib, pathlib, sys
p=pathlib.Path(sys.argv[1])
assert hashlib.sha256(p.read_bytes()).hexdigest() == "1d7dc4d0f2bbcc2a871bb954ff4a5df63048dea9c16f5f1e9bc8260fa41a1004", "VICE source checksum mismatch"' "$archive"
if [ ! -d "$source_dir/vice-3.8" ]; then
    tar -xzf "$archive" -C "$source_dir"
fi
cd "$source_dir/vice-3.8"
./configure --prefix="$root/tools/vice" --enable-gtk3ui \
    --disable-html-docs --disable-pdf-docs --disable-realdevice \
    --without-alsa --without-pulse
make -j "${JOBS:-2}"
make install
