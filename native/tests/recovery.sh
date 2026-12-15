#!/bin/sh
# Disposable Linux fixture.  Only fixed test programs in this private directory.
set -eu
mkdir isolated
cp check-no-alsa loader companion.so isolated/
cd isolated

# The budget is synthetic.  No service manager or UI participates.
supervise() {
    scenario=$1
    remaining=$2
    : > attempts
    if [ "$remaining" -lt 2 ]; then
        rmdir ticket
        echo blocked
        return
    fi
    if rmdir ticket 2>/dev/null; then
        echo trial >> attempts
        case $scenario in
            missing) set -- ./check-no-alsa ;;
            hang|skip) set -- ./loader "$scenario" ;;
            *) exit 2 ;;
        esac
        status=0
        timeout -k 1 2 qemu-arm -L /usr/arm-linux-gnueabi "$@" >trial.log 2>&1 || status=$?
        echo "$status" > trial.status
    fi
    echo baseline >> attempts
    if timeout -k 1 5 qemu-arm -L /usr/arm-linux-gnueabi ./loader 2>baseline.log; then
        echo baselinePassed
    else
        echo recoveryPending
    fi
}

check() {
    supervise "$1" "$2" > result
    test ! -e ticket
    grep -qx "$3" result
    test "$(cat attempts)" = "$4"
    if [ "$4" = "$both" ]; then
        status=$(cat trial.status)
        case $1 in
            missing)
                test "$status" = 127
                grep -Fq 'hook.so: cannot open shared object file' trial.log ;;
            hang)
                test "$status" = 124
                grep -qx waiting trial.log ;;
            skip)
                test "$status" = 0
                grep -qx unmapped trial.log ;;
        esac
    fi
}

both='trial
baseline'
for fault in missing hang skip; do
    # Simulate a UI that exits immediately after requesting the trial.
    (mkdir ticket)
    check "$fault" 2 baselinePassed "$both"
done

# Insufficient simulated capacity must leave the baseline untouched.
mkdir ticket
check missing 1 blocked ''
# Off before launch cancels the ticket.
mkdir ticket
rmdir ticket
check missing 2 baselinePassed baseline

# No retry if the baseline itself fails.
mv companion.so unavailable
mkdir ticket
check missing 2 recoveryPending "$both"
grep -Fq 'companion.so' baseline.log
echo 'Isolated ARM recovery checks passed'
