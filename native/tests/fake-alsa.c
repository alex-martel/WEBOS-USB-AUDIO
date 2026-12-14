// Test double for the next PCM open.  It never touches an audio device.
#include <alsa/asoundlib.h>
#include <assert.h>
#include <errno.h>
#include <string.h>

static _Thread_local struct {
    const char *name;
    snd_pcm_t **pcm;
    snd_pcm_stream_t stream;
    int mode, result;
    unsigned calls;
} expected;

__attribute__((visibility("default")))
void fake_expect(snd_pcm_t **pcm, const char *name, snd_pcm_stream_t stream, int mode, int result)
{
    expected = (__typeof__(expected)){name, pcm, stream, mode, result, 0};
}

__attribute__((visibility("default")))
unsigned fake_calls(void)
{
    return expected.calls;
}

__attribute__((visibility("default")))
int snd_pcm_open(snd_pcm_t **pcm, const char *name, snd_pcm_stream_t stream, int mode)
{
    assert(++expected.calls == 1);
    assert(pcm == expected.pcm && stream == expected.stream && mode == expected.mode);
    assert(name == expected.name || (name && expected.name && !strcmp(name, expected.name)));
    assert(errno == EDOM);
    *pcm = (snd_pcm_t *)&expected;
    errno = EIO;
    return expected.result;
}
