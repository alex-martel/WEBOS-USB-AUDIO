#!/bin/sh
# Run inside the Linux toolchain image from a fresh source directory.
set -eu

compile() {
    arm-linux-gnueabi-gcc -std=gnu11 -march=armv7-a -mfloat-abi=soft \
        -isystem /opt/alsa/usr/include -ffile-prefix-map="$PWD"=. \
        -Wall -Wextra -Werror -Wformat=2 -O2 -D_FORTIFY_SOURCE=2 \
        -fstack-protector-strong -fvisibility=hidden \
        -Wl,-z,relro,-z,now,-z,noexecstack,-z,defs,-z,text "$@"
}

compile -fPIE -pie -o probe probe.c -ldl
compile -fPIE -pie -o loader tests/loader.c -ldl
compile -fPIE -pie -Wl,--wrap=read -o check-endpoint endpoint.c tests/endpoint.c

# Link the hook before the fake provider in the test executable only.
compile -fPIC -shared -Wl,--version-script=exports.map,--no-undefined-version \
    -DUA_TRIAL -o hook.so interposer.c endpoint.c -ldl
compile -fPIC -shared -Wl,--version-script=tests/fake.map -o fake.so tests/fake-alsa.c
compile -fPIC -shared -Wl,--version-script=tests/fake.map,-soname,libasound.so.2 -o no-plug.so tests/fake-alsa.c
compile -fPIE -pie -o check-interposer tests/interposer.c ./hook.so ./fake.so -pthread
compile -fPIE -pie -o check-no-alsa tests/no-alsa.c ./hook.so

# Without UA_TRIAL there is no activation interface.
compile -fPIC -shared -Wl,--version-script=exports.map,--no-undefined-version \
    -o disabled.so interposer.c endpoint.c -ldl
compile -fPIE -pie -o check-disabled tests/interposer.c ./disabled.so ./fake.so -pthread

compile -fPIE -pie -o check-conversion tests/conversion.c -ldl \
    -L/opt/alsa/usr/lib/arm-linux-gnueabi -lasound
