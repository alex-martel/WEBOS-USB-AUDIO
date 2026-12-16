#!/bin/sh
# Run in a disposable container.  Build twice with independent source paths.
set -eu
# Only the emulated ARM child receives the preload.  Never set it on the host.
playback() {
    qemu-arm -L "$PWD/guest" \
        -E LD_LIBRARY_PATH=/opt/alsa/usr/lib/arm-linux-gnueabi \
        -E LD_PRELOAD="$1" ./check-conversion "$2" "$3" "$4" "$5"
}

libc=/usr/arm-linux-gnueabi/lib/libc.so.6
loader=/usr/arm-linux-gnueabi/lib/ld-linux.so.3
alsa=/opt/alsa/usr/lib/arm-linux-gnueabi/libasound.so.2
for pass in first second; do
    mkdir "$pass"
    cp -R trial.sh build.sh probe.c endpoint.c endpoint.h exports.map interposer.c tests "$pass/"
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
        mkdir -p guest/proc guest/run/ua-trial
        ln -s /usr/arm-linux-gnueabi/lib guest/lib
        qemu-arm -L "$PWD/guest" ./check-endpoint
        mv fixture guest/proc/asound
        ln -s guest/proc/asound fixture
        mkfifo events
        exec 7<>events
        timeout_status=0
        qemu-arm -L "$PWD/guest" ./probe watch-input <&7 || timeout_status=$?
        test "$timeout_status" = 10
        qemu-arm -L "$PWD/guest" ./probe wake-watch events
        qemu-arm -L "$PWD/guest" ./probe watch-input <&7
        read -r wake_line <&7
        test -z "$wake_line"
        exec 7>&-
        # QEMU user mode supplies guest maps, but no matching guest map_files.
        # Exercise the exact lookup with a small proc fixture, then dlopen on ARM.
        mkdir -p proc/self/map_files
        printf '1000-2000 r-xp 00000000 00:00 0\n' > proc/self/maps
        ln -s "$loader" proc/self/map_files/1000-2000
        sed 's|"/proc/self/|"proc/self/|g; s/^int main(/int probe_main(/' probe.c > mapping-test.c
        cat >> mapping-test.c <<'C'
int main(int argc, char **argv)
{
    return argc == 3 && same_mapping(0x1000, argv[1]) &&
           !same_mapping(0x1000, argv[2]) && !same_mapping(0x2000, argv[1]) &&
           !unlink("proc/self/map_files/1000-2000") && !same_mapping(0x1000, argv[1])
           ? 0 : 1;
}
C
        arm-linux-gnueabi-gcc -O2 mapping-test.c -ldl -o mapping-test
        qemu-arm -L "$PWD/guest" ./mapping-test "$loader" "$libc"
        qemu-arm -L "$PWD/guest" ./probe ./hook.so "$alsa"
        if qemu-arm -L "$PWD/guest" ./probe ./hook.so "$alsa" ./hook.so "$libc" 2> rejection; then
            echo 'Probe accepted a mismatched service loader' >&2
            exit 1
        fi
        grep -Fq 'loaders or C libraries differ' rejection
        if qemu-arm -L "$PWD/guest" ./probe ./hook.so ./no-plug.so 2> rejection; then
            echo 'Probe accepted ALSA without plug support' >&2
            exit 1
        fi
        grep -Fq '_snd_pcm_plug_open' rejection
        if qemu-arm -L "$PWD/guest" ./probe ./missing.so "$alsa" 2> rejection; then
            echo 'Probe accepted a missing hook' >&2
            exit 1
        fi
        grep -Fq './missing.so' rejection
        sh ../check-elf.sh disabled.so disabled "$libc" "$loader" "$alsa"
        # The C3 libc exposes memchr as a GNU indirect function.  Exercise
        # that static inventory without executing or distributing LG code.
        sed '/^libc.so.6 memchr@/s/ FUNC / IFUNC /' exports > indirect
        grep -q ' memchr@GLIBC_2.4 IFUNC ' indirect
        awk -f ../check-exports.awk indirect actual.imports
        sed 's/memchr@GLIBC_2.4 /memchr@GLIBC_2.99 /; / __stack_chk_guard@/s/ OBJECT 4$/ OBJECT 8/' indirect > invalid
        if awk -f ../check-exports.awk invalid actual.imports > rejection; then
            echo 'Accepted wrong symbol version or guard size' >&2
            exit 1
        fi
        grep -Fq 'memchr@GLIBC_2.4' rejection
        grep -Fq '__stack_chk_guard@GLIBC_2.4' rejection
        # Rejected runtimes must never reach ticket creation.
        reject_runtime() {
            reason=$1
            shift
            if sh tests/recovery.sh "$@" 2> rejection; then
                echo 'Accepted incompatible runtime' >&2
                exit 1
            fi
            test ! -e isolated
            grep -Fq "$reason" rejection
        }
        reject_runtime 'Expected libc.so.6' "$loader" "$libc" "$alsa"
        reject_runtime 'missing-libc.so' missing-libc.so "$loader" "$alsa"
        reject_runtime 'missing-loader.so' "$libc" missing-loader.so "$alsa"
        reject_runtime 'missing.so' "$libc" "$loader" missing.so
        # Correct SONAME and PCM open, but no plug.
        reject_runtime 'Missing runtime export: libasound.so.2 _snd_pcm_plug_open@ALSA_0.9' \
            "$libc" "$loader" no-plug.so
        sh tests/recovery.sh "$libc" "$loader" "$alsa"
        qemu-arm -L "$PWD/guest" ./check-no-alsa
        qemu-arm -L "$PWD/guest" ./check-disabled disabled
        qemu-arm -L "$PWD/guest" ./check-interposer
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
cmp first/probe second/probe
cmp first/check-endpoint second/check-endpoint
if sh check-elf.sh first/loader hook "$libc" "$loader" "$alsa" 2>/dev/null; then
    echo 'ELF checker accepted an executable as a library' >&2
    exit 1
fi
echo 'ARM ELF, loader, routing and reproducibility checks passed'
