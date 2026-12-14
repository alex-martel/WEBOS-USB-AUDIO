// Even with the fixture opt-in present, the ordinary build must pass through.
#include <alsa/asoundlib.h>
#include <assert.h>
#include <errno.h>
#include <stdlib.h>

void fake_expect(snd_pcm_t **, const char *, snd_pcm_stream_t, int, int);
unsigned fake_calls(void);

int main(void)
{
    snd_pcm_t *pcm = NULL;
    assert(setenv("UA_TEST_DEVICE", "DAC", 1) == 0);
    assert(setenv("UA_TEST_DECISION", "conversionCandidate", 1) == 0);
    fake_expect(&pcm, "hw:2,0", SND_PCM_STREAM_PLAYBACK, 0, -EBUSY);
    errno = EDOM;
    int result = snd_pcm_open(&pcm, "hw:2,0", SND_PCM_STREAM_PLAYBACK, 0);
    assert(result == -EBUSY && errno == EIO && pcm && fake_calls() == 1);
    return 0;
}
