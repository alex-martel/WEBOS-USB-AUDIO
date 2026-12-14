// Test the public ALSA declarations without opening or redirecting any PCM.
#include <alsa/asoundlib.h>
#include <stdio.h>

_Static_assert(sizeof(void *) == 4, "expected a 32-bit target");
typedef int (*pcm_open_fn)(snd_pcm_t **, const char *, snd_pcm_stream_t, int);
_Static_assert(_Generic(&snd_pcm_open, pcm_open_fn: 1, default: 0),
               "unexpected ALSA signature");

__attribute__((visibility("default")))
int ua_probe(const char *label)
{
    char text[32];
    return snprintf(text, sizeof(text), "%s:%d", label, SND_PCM_FORMAT_S16_LE);
}
