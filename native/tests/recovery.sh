#!/bin/sh
# Disposable Linux fixture.  Only the emulated ARM child gets the preload.
set -eu
umask 077
# Check the exact fixture before creating any request or ticket.
sh ../check-elf.sh hook.so hook "$@"
mkdir isolated
cp loader companion.so hook.so check-no-alsa isolated/
cd isolated
base=$PWD
mkdir request
cd request
owner=$$
read -r uptime _ < /proc/uptime
deadline=$((${uptime%%.*} + 30))
export UA_TEST_MARKER='keep this'

# Launch from a different working directory than the requester.  Consume
# before checking freshness so a rejected request cannot become valid later.
launch() (
    cd "$base"
    preload=./companion.so
    if rmdir request/ticket 2>/dev/null &&
        [ request -ef "/proc/$owner/cwd" ] &&
        read -r now _ < /proc/uptime &&
        [ "${now%%.*}" -lt "$deadline" ]; then
        preload=$preload:./hook.so
    fi
    exec timeout -k 1 3 qemu-arm -L /usr/arm-linux-gnueabi \
        -E LD_PRELOAD="$preload" ./loader 'two words' ''
)

# Two starts compete for a single ticket.  A later restart must stay stock.
mkdir ticket
launch > first &
one=$!
launch > second &
two=$!
wait "$one"
wait "$two"
test "$(sort first second)" = 'stock
trial'
launch > result
grep -qx stock result

# Expired, wrong working directory, exited requester and explicit cancellation.
mkdir ticket
deadline=0 launch > result
grep -qx stock result
test ! -e ticket
mkdir ticket
cd ..
launch > request/result
cd request
grep -qx stock result
test ! -e ticket
true &
other=$!
wait "$other"
mkdir ticket
owner=$other launch > result
grep -qx stock result
test ! -e ticket
mkdir ticket
rmdir ticket
launch > result
grep -qx stock result

# A hung trial loses its ticket before exec.  The next launch is clean.
mkdir ticket
status=0
UA_TEST_HANG=1 launch > result || status=$?
test "$status" = 124
grep -qx trial result
launch > result
grep -qx stock result

# Missing preloads can be ignored.  A direct dependency fails before main.
mv ../hook.so ../unavailable
mkdir ticket
if launch > result 2> trial.log; then exit 1; fi
grep -Fq 'hook.so' trial.log
test ! -e ticket
status=0
(cd ..; qemu-arm -L /usr/arm-linux-gnueabi ./check-no-alsa) 2> missing.log || status=$?
test "$status" = 127
grep -Fq 'hook.so: cannot open shared object file' missing.log
launch > result
grep -qx stock result

# A failed stock launch must surface without a retry.
mv ../companion.so ../unavailable-stock
if launch > result 2> baseline.log; then exit 1; fi
grep -Fq 'companion.so' baseline.log
echo 'Isolated ARM ticket and stock launch checks passed'
