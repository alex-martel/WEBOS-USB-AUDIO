#!/bin/sh
# Run in a disposable container.  Build twice with independent source paths.
set -eu
# Only the emulated ARM child receives the preload.  Never set it on the host.
playback() {
    qemu-arm -L /usr/arm-linux-gnueabi \
        -E LD_LIBRARY_PATH=/opt/alsa/usr/lib/arm-linux-gnueabi \
        -E LD_PRELOAD="$1" ./check-conversion "$2" "$3" "$4" "$5"
}

for pass in first second; do
    mkdir "$pass"
    cp -R build.sh endpoint.c endpoint.h exports.map interposer.c tests "$pass/"
    (
        cd "$pass"
        sh build.sh
        # A real, unrelated library with an identifiable path for the paired case.
        cp /usr/arm-linux-gnueabi/lib/libm.so.6 companion.so
        deps=$(arm-linux-gnueabi-readelf -Wd check-conversion)
        if printf '%s\n' "$deps" | grep -E 'NEEDED.*(hook|disabled|companion)\.so' >/dev/null; then
            echo 'Conversion client must not link a test preload' >&2
            exit 1
        fi
        qemu-arm -L /usr/arm-linux-gnueabi ./check-endpoint
        sh ../check-elf.sh hook.so hook
        sh ../check-elf.sh disabled.so disabled
        sh tests/recovery.sh
        qemu-arm -L /usr/arm-linux-gnueabi ./check-no-alsa
        qemu-arm -L /usr/arm-linux-gnueabi ./check-disabled disabled
        qemu-arm -L /usr/arm-linux-gnueabi ./check-interposer
        for format in S24_3LE S32_LE S16_LE; do
            sed "s/TARGET_FORMAT/$format/" tests/virtual.conf > virtual.conf
            for mode in off on; do
                for access in rw mmap; do
                    playback ./hook.so "$format" "$mode" "$access" alone
                    playback ./companion.so:./hook.so "$format" "$mode" "$access" paired
                done
            done
        done
        # Fresh processes with positive fixture consent must still stay direct.
        sed "s/TARGET_FORMAT/S32_LE/" tests/virtual.conf > virtual.conf
        playback ./disabled.so S32_LE on rw disabled
        playback "" S32_LE on rw stock
        sha256sum disabled.so hook.so
    )
done
cmp first/check-conversion second/check-conversion
cmp first/disabled.so second/disabled.so
cmp first/hook.so second/hook.so
cmp first/check-endpoint second/check-endpoint
if sh check-elf.sh first/loader hook 2>/dev/null; then
    echo 'ELF checker accepted an executable as a library' >&2
    exit 1
fi
echo 'ARM ELF, loader, routing and reproducibility checks passed'
