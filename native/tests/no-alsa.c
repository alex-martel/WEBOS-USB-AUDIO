#include <alsa/asoundlib.h>
#include <assert.h>
#include <errno.h>

int main(void)
{
    snd_pcm_t *pcm = NULL;
    assert(snd_pcm_open(&pcm, "hw:2,0", SND_PCM_STREAM_PLAYBACK, 0) == -ENOSYS);
    assert(!pcm);
    return 0;
}
