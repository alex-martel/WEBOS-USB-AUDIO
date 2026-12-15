// The real ARM libasound writes to a virtual file PCM, never to hardware.
#define _GNU_SOURCE
#include <alsa/asoundlib.h>
#include <dlfcn.h>
#include <assert.h>
#include <errno.h>
#include <stdint.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

_Static_assert(sizeof(void *) == 4, "expected a 32-bit target");
typedef int (*pcm_open_fn)(snd_pcm_t **, const char *, snd_pcm_stream_t, int);
_Static_assert(_Generic(&snd_pcm_open, pcm_open_fn: 1, default: 0),
               "unexpected ALSA signature");

// A skipped preload can still leave a working PCM.  Check the actual provider.
static void check_provider(const char *symbol, const char *suffix)
{
    Dl_info info;
    void *address = dlsym(RTLD_DEFAULT, symbol);
    assert(address && dladdr(address, &info));
    size_t len = strlen(info.dli_fname), n = strlen(suffix);
    if (len < n || strcmp(info.dli_fname + len - n, suffix)) {
        fprintf(stderr, "%s resolved to %s, expected %s\n", symbol, info.dli_fname, suffix);
        exit(1);
    }
}

static void require_ok(const char *operation, int result)
{
    if (result < 0) {
        fprintf(stderr, "%s: %s\n", operation, snd_strerror(result));
        exit(1);
    }
}

static void verify(const char *path, const int16_t *samples, size_t count, unsigned width)
{
    FILE *file = fopen(path, "rb");
    assert(file);
    for (size_t i = 0; i < count; ++i) {
        // Linear signed widening preserves amplitude by appending low zero bits.
        uint32_t word = (uint32_t)(uint16_t)samples[i] << (8 * (width - 2));
        for (unsigned b = 0; b < width; ++b) {
            int actual = fgetc(file);
            int expected = (word >> (8 * b)) & 255;
            if (actual != expected) {
                fprintf(stderr, "%s sample %zu byte %u: got %d, expected %d\n",
                        path, i, b, actual, expected);
                exit(1);
            }
        }
    }
    assert(fgetc(file) == EOF && !ferror(file));
    assert(fclose(file) == 0);
}

int main(int argc, char **argv)
{
    // Refuse a normal audio host even if someone invokes the test by hand.
    if (argc != 5 || access("/dev/snd", F_OK) == 0 || errno != ENOENT ||
        access("virtual.conf", R_OK) != 0 ||
        setenv("ALSA_CONFIG_PATH", "./virtual.conf", 1) != 0) {
        fputs("Requires the isolated virtual PCM fixture\n", stderr);
        return 1;
    }
    unsigned width = snd_pcm_format_physical_width(snd_pcm_format_value(argv[1])) / 8;
    assert(width == 2 || width == 3 || width == 4);
    bool enabled = !strcmp(argv[2], "on");
    bool native = !strcmp(argv[1], "S16_LE");
    bool stock = !strcmp(argv[4], "stock");
    bool disabled = !strcmp(argv[4], "disabled");
    bool paired = !strcmp(argv[4], "paired");
    assert(stock || disabled || paired || !strcmp(argv[4], "alone"));
    check_provider("snd_pcm_open", stock ? "/libasound.so.2" :
                   disabled ? "/disabled.so" : "/hook.so");
    if (paired) check_provider("cos", "/companion.so");
    bool redirect = enabled && !native && !stock && !disabled;
    assert(setenv("UA_TEST_DECISION", native ? "nativeSupported" : "conversionCandidate", 1) == 0);
    bool mmap = !strcmp(argv[3], "mmap");
    const char *path = redirect ? "converted.raw" : "direct.raw";
    assert(access("direct.raw", F_OK) != 0 && access("converted.raw", F_OK) != 0);
    if (enabled)
        assert(setenv("UA_TEST_DEVICE", "DAC", 1) == 0);
    else
        assert(unsetenv("UA_TEST_DEVICE") == 0);

    snd_pcm_t *pcm = NULL;
    require_ok("open", snd_pcm_open(&pcm, "hw:2,0", SND_PCM_STREAM_PLAYBACK, 0));
    if (snd_pcm_type(pcm) != (redirect ? SND_PCM_TYPE_PLUG : SND_PCM_TYPE_FILE)) {
        snd_pcm_close(pcm);
        fputs("Unexpected PCM route\n", stderr);
        return 1;
    }
    snd_pcm_access_t access_mode = mmap ? SND_PCM_ACCESS_MMAP_INTERLEAVED :
                                         SND_PCM_ACCESS_RW_INTERLEAVED;
    require_ok("configure", snd_pcm_set_params(pcm, SND_PCM_FORMAT_S16_LE,
               access_mode, 2, 48000, 0, 100000));
    enum { frames = 1024 };
    int16_t samples[frames * 2];
    const int16_t pattern[] = {0, -1, 1, INT16_MIN, INT16_MAX, -12345, 0x1234, -256};
    for (size_t i = 0; i < frames * 2; ++i)
        samples[i] = pattern[i % (sizeof(pattern) / sizeof(*pattern))];

    snd_pcm_sframes_t n = mmap ? snd_pcm_mmap_writei(pcm, samples, frames) :
                                 snd_pcm_writei(pcm, samples, frames);
    require_ok("write", n);
    assert(n == frames);
    require_ok("drain", snd_pcm_drain(pcm));
    require_ok("close", snd_pcm_close(pcm));
    assert(access(redirect ? "direct.raw" : "converted.raw", F_OK) != 0);
    verify(path, samples, frames * 2, redirect ? width : 2);
    assert(unlink(path) == 0);
    printf("ALSA %s %s %s %s %s: %d stereo frames verified\n",
           snd_asoundlib_version(), argv[4], argv[2], redirect ? argv[1] : "direct S16_LE",
           argv[3], frames);
    return 0;
}
