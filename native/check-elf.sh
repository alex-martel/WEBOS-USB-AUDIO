#!/bin/sh
# Both builds expose only the versioned PCM open entry point.
set -eu
export LC_ALL=C
if [ "$#" != 5 ]; then
    echo "Usage: $0 library hook|disabled libc loader libasound" >&2
    exit 2
fi
elf=$(arm-linux-gnueabi-readelf -WhlAdV --dyn-syms "$1")
require() {
    if ! printf '%s\n' "$elf" | grep -E "$1" >/dev/null; then
        printf 'Missing ELF property: %s\n' "$1" >&2
        exit 1
    fi
}

arm_abi() {
    require 'Class: +ELF32'
    require 'Data: .*little endian'
    require 'Machine: +ARM$'
    require 'Flags: +0x5000200, Version5 EABI, soft-float ABI'
    require 'Type: +DYN '
}

arm_abi
require 'Tag_CPU_arch: v7$'
require 'Type: +DYN .*Shared object'
require 'GNU_STACK .* RW +0x'
require 'GNU_RELRO'
require 'BIND_NOW'
require 'UND __stack_chk_guard@GLIBC_2\.4 '
require 'UND __stack_chk_fail@GLIBC_2\.4 '
require 'UND __snprintf_chk@GLIBC_2\.4 '
if printf '%s\n' "$elf" | grep -E 'TEXTREL|RPATH|RUNPATH|INTERP|LOAD .* RWE' >/dev/null; then
    echo 'Unexpected relocation, loader path or writable executable segment' >&2
    exit 1
fi
deps=$(printf '%s\n' "$elf" | awk '/\(NEEDED\)/ {print $NF}')
exports=$(printf '%s\n' "$elf" | awk '$5 ~ /^(GLOBAL|WEAK)$/ && $7 != "UND" && $7 != "ABS" {print $8}')
expected_deps='[libc.so.6]
[ld-linux.so.3]'
case $2 in hook|disabled) ;; *) exit 2 ;; esac
symbol='snd_pcm_open@@ALSA_0.9'
if [ "$deps" != "$expected_deps" ] || [ "$exports" != "$symbol" ]; then
    printf 'Unexpected dependencies or exports: %s / %s\n' "$deps" "$exports" >&2
    exit 1
fi

# Match version indices to the supplying SONAME, including weak references.
printf '%s\n' "$elf" | awk '
    $7 == "UND" && $8 {
        name[++n] = $8
        weak[n] = ($5 == "WEAK")
        gsub(/[()]/, "", $9)
        version[n] = $9
    }
    /File:/ {for (i=1; i<NF; i++) if ($i == "File:") file = $(i+1)}
    /Name: .*Version:/ {provider[$NF] = file}
    END {
        for (i=1; i<=n; i++) {
            lib = provider[version[i]]
            if (weak[i]) lib = lib ? "WEAK:" lib : "WEAK"
            print lib, name[i]
        }
    }' | sort > actual.imports
awk -v mode="$2" 'mode != "disabled" || $2 !~ /^(open|memcpy)@/' tests/imports |
    sort > expected.imports
diff -u expected.imports actual.imports

# Compare the exact providers, never the highest GLIBC version string.
# RTLD_NEXT needs the default PCM entry point.  Require built-in plug support
# for this first trial.  Symbols alone cannot prove ALSA configuration works.
provider() {
    elf=$(arm-linux-gnueabi-readelf -Whd --dyn-syms "$2")
    arm_abi
    soname=$(printf '%s\n' "$elf" | awk '/\(SONAME\)/ {print $NF}')
    if [ "$soname" != "[$1]" ]; then
        echo "Expected $1, got $soname" >&2
        exit 1
    fi
    printf '%s\n' "$elf" | awk -v lib="$1" '
        $5 ~ /^(GLOBAL|WEAK)$/ && $6 == "DEFAULT" && $7 ~ /^[0-9]+$/ {
            if (lib == "libasound.so.2" && $8 !~ /@@/) next
            sub(/@@/, "@", $8)
            print lib, $8, $4, $3
        }'
}

provider libc.so.6 "$3" > exports
provider ld-linux.so.3 "$4" >> exports
provider libasound.so.2 "$5" >> exports
awk -f "$(dirname "$0")/check-exports.awk" exports actual.imports >&2
