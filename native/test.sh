#!/bin/sh
# Run in a disposable container.  Build twice with independent source paths.
set -eu
for pass in first second; do
    mkdir "$pass"
    cp -R build.sh eligibility.c eligibility.h endpoint.c endpoint.h exports.map interposer.c tests "$pass/"
    (
        cd "$pass"
        sh build.sh
        sh ../check-elf.sh probe.so
        qemu-arm -L /usr/arm-linux-gnueabi ./loader
        qemu-arm -L /usr/arm-linux-gnueabi ./check-eligibility
        qemu-arm -L /usr/arm-linux-gnueabi ./check-endpoint
        sh ../check-elf.sh hook.so hook
        sh ../check-elf.sh disabled.so disabled
        sh tests/recovery.sh
        qemu-arm -L /usr/arm-linux-gnueabi ./check-no-alsa
        qemu-arm -L /usr/arm-linux-gnueabi ./check-disabled
        qemu-arm -L /usr/arm-linux-gnueabi ./check-interposer
        for format in S24_3LE S32_LE S16_LE; do
            sed "s/TARGET_FORMAT/$format/" tests/virtual.conf > virtual.conf
            for mode in off on; do
                for access in rw mmap; do
                    qemu-arm -L /usr/arm-linux-gnueabi \
                        -E LD_LIBRARY_PATH=/opt/alsa/usr/lib/arm-linux-gnueabi \
                        ./check-conversion "$format" "$mode" "$access"
                done
            done
        done
        sha256sum probe.so hook.so
    )
done
cmp first/check-conversion second/check-conversion
cmp first/disabled.so second/disabled.so
cmp first/hook.so second/hook.so
cmp first/check-eligibility second/check-eligibility
cmp first/probe.so second/probe.so
if sh check-elf.sh first/loader 2>/dev/null; then
    echo 'ELF checker accepted an executable as a library' >&2
    exit 1
fi
echo 'ARM ELF, loader, routing and reproducibility checks passed'
