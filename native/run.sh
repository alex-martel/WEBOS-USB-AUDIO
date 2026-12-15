#!/bin/sh
set -eu
cd "$(dirname "$0")"
engine=${CONTAINER_ENGINE:-docker}
image=localhost/ua-arm32:bookworm
context=$(mktemp -d)
trap 'rmdir "$context"' EXIT
"$engine" build -t "$image" -f Containerfile "$context"
# Use a fresh tmpfs for synthetic proc entries.  Host overlay inode numbers
# and directory offsets can exceed the range of ARM32 stat and readdir.
tar --format=ustar -cf - build.sh check-elf.sh check-exports.awk test.sh trial.sh probe.c endpoint.c endpoint.h \
    interposer.c exports.map tests/selection.h tests/interposer.c tests/no-alsa.c \
    tests/imports tests/recovery.sh tests/conversion.c tests/virtual.conf \
    tests/fake-alsa.c tests/fake.map tests/loader.c tests/endpoint.c |
    "$engine" run --rm -i --network=none --cap-drop=ALL --tmpfs /tmp:rw,exec,nosuid,nodev,size=64m,mode=1777 "$image" sh -ec '
        mkdir src
        cd src
        tar xf -
        sh test.sh
    '
