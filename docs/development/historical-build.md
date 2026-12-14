# Historical C3 proof of concept

The owner recovered the command and linker map from the original execution history and reported successful playback on the C3 with the original binary.  See the [hardware findings](findings.md).  This recipe records that experiment only.  It does not select production compiler flags or authorize loading the library.

## Verified Linux build

The local VM used Lima 2.3.1 with Debian 12 ARM64 (genericcloud 20261130-2678).  The Mac hosted the VM and compared the outputs.  All compilation and linking ran under Linux.  The original ChatGPT host architecture is unknown.

The VM was created with `limactl start -y --name=webos-audio --plain --mount-none --cpus=4 --memory=4 --disk=20 template:debian-12`.  The template can change.  The guest used Debian packages curl, ca-certificates, libtinfo6, libxml2, libz3-4 and binutils-arm-linux-gnueabi 2.40-2 for inspection.  The compiler came from the [Swift 6.2.1 Linux ARM64 archive](https://download.swift.org/swift-6.2.1-release/ubuntu2204-aarch64/swift-6.2.1-RELEASE/swift-6.2.1-RELEASE-ubuntu22.04-aarch64.tar.gz).  Verify these observed SHA-256 values when repeating the experiment.

| Input | SHA-256 |
|---|---|
| Swift archive | `ab5f3eb0349c575c38b96ed10e9a7ffa2741b0038285c12d56251a38749cadf0` |
| clang | `2d2d069cc9a874bcedcbfe4cff04f877f34055840736d7d02659dce3d9d3df6e` |
| ld.lld | `e8b330e0ceae0a5f0320184bf3579428b98c7f53a35c7022a6900cc93f7ed35f` |

In the existing guest, use `$HOME/swift621` first on PATH.  It contains clang, clang-17, lld and ld.lld extracted from the archive's usr/bin directory.  The private source copy is in `$HOME/comparison`.  The two matching outputs are alt1.so and alt2.so there.  The earlier Swift 6.0.1 trial in `$HOME/toolchain` also reported version 17.0.0 but produced 3916 bytes with different ARM code.  Its outputs are pass1.so and pass2.so.

For the exact comparison, each build ran as the guest user inside a network namespace with no external network.  Copy only the source to a fresh private working directory.  Use the map and flags below with input `lg-usb-plug.c`, map `exports.map` and output `/mnt/data/lg-usb-plug.so` in the isolated guest.  Check that the output path is unused and move the result to a new private location before repeating.  Compare each result to the host reference without transferring the original to the guest.

## Private Linux reproduction

Use a private local Linux workspace with the original source available read-only at `research/lg-usb-plug.c`.  Keep all research files and derived binaries out of Git, public build contexts, uploads and CI.  The original build used Clang and LLD without an ARM sysroot, ALSA headers or explicit libc or libdl linkage.  Both tool comments in the reference identify version 17.0.0 from swiftlang/llvm-project revision `10999b6d034fe318f3d56c83bddb6572593a8bb0`.

The recovered command used the adapted output name `research/lg-usb-plug-rebuilt.so`.  This transcription changes only the map and output paths to use a fresh private directory.  Run from the repository root.  Never use the reference as an output.

```sh
set -eu
umask 077
work=$(mktemp -d)
printf 'Private build directory %s\n' "$work"
cat > "$work/exports.map" <<'MAP'
ALSA_0.9 {
    global: snd_pcm_open;
    local: *;
};
MAP

clang --target=arm-linux-gnueabi \
    -march=armv7-a \
    -mfloat-abi=soft \
    -fPIC \
    -fno-builtin \
    -fno-stack-protector \
    -O2 \
    -shared \
    -nostdlib \
    -fuse-ld=lld \
    -Wl,--version-script="$work/exports.map" \
    -Wl,--hash-style=both \
    -o "$work/lg-usb-plug-rebuilt.so" \
    research/lg-usb-plug.c

file="$work/lg-usb-plug-rebuilt.so"
sha256sum "$file"
arm-linux-gnueabi-readelf -W -h -A -l -d --dyn-syms -V -p .comment "$file"
```

Inspect statically.  No execution or preloading is needed.  The original ELF base version definition contains `/mnt/data/lg-usb-plug.so`.  A different output name can change the string table, layout, size and digest.  For byte comparison use the original output path only inside a fresh isolated filesystem with no host mount at that path.  Keep the original input read-only elsewhere.  Compare hashes separately from ABI compatibility.

## Reference checks

Two independent build directories produced identical files.  Both passed a direct cmp against the original on the Mac.  No ELF bytes were edited.  The rebuilt libraries were never loaded.

- Source size 1812 bytes.  Binary size 4092 bytes.
- Little-endian ELF32 ARM shared object, EABI5, flags `0x05000200`, soft-float calling convention.
- Sole defined dynamic export `snd_pcm_open@@ALSA_0.9`.  The default version matches libumi's versioned import.  The map hides other definitions.  Both GNU and System V symbol hashes are present.
- Undefined dynamic symbols `dlsym`, `open`, `write`, `close` and `read`.  No DT_NEEDED entries.  The object relies on the loading process's symbol scope.

## ABI and compiler review

| Historical choice | Assumption and production check |
|---|---|
| ARM Linux EABI, ARMv7-A, soft float | The flags select a 32-bit target and software floating point.  Check CPU attributes and calling convention for each supported platform.  ELF flags alone do not prove instruction compatibility. |
| Handwritten ALSA types | The opaque handle and pointer depth agree with the expected interface.  The wrapper and function pointer use int for the stream where ALSA uses snd_pcm_stream_t.  Playback is assumed to be zero.  Use target ALSA declarations and SND_PCM_STREAM_PLAYBACK to avoid relying on enum representation.  Preserve mode and return semantics. |
| Handwritten file I/O | Variadic open and integer close match the usual forms.  Read and write use int and unsigned for ssize_t and size_t.  Their widths fit this target but can truncate on 64-bit hosts.  Use target headers, named open flags and errno values.  Handle short reads and interruption.  Remove the predictable log file entirely. |
| Dynamic lookup | The dlsym pointer signature is plausible.  The literal handle assumes the target's RTLD_NEXT encoding.  Resolving an unversioned name assumes the next visible definition has the correct ABI.  Test actual lookup order with synthetic libraries, including another preload, missing symbols and recursion.  Use dlfcn.h and check dlerror.  The prototype returns -38 on lookup failure, even for unrelated calls.  There is no pass-through without a real function. |
| PIC, shared linking, O2 and LLD | Position-independent code supports a shared object.  Optimization and linker choice affect emitted code and layout.  Pin tools and check both symbol hashes and the export version independently of size. |
| Disabled builtins and standard linkage | Disabling builtins limits compiler substitutions.  It cannot guarantee freedom from runtime helper calls.  With -nostdlib the driver omits standard startup files and default libraries.  Missing symbols can fail at load or first call.  Evaluate normal linking against a pinned compatible sysroot with explicit dependencies and strict undefined-symbol checks.  Inspect libc version requirements and test loading in isolation. |
| Disabled stack protection | This removes a safeguard in code with stack buffers.  Evaluate -fstack-protector-strong with the target runtime, verify guard and failure-handler availability, and inspect stack permissions and relocation protection.  Do not disable protection to match the prototype's size. |

Before choosing production defaults, compare a hardened candidate against this baseline using public headers and synthetic tests.  Keep the historical recipe separate from the [development plan](roadmap.md).
