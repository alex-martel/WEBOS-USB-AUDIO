#define _GNU_SOURCE
#include "endpoint.h"
#include <dlfcn.h>
#include <errno.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

#ifdef UA_FIXTURE_ONLY
// Supplied only by the synthetic test harness.
int ua_fixture_selection(struct ua_endpoint *ep);
#endif

static int selection(struct ua_endpoint *ep)
{
#ifdef UA_FIXTURE_ONLY
    return ua_fixture_selection(ep);
#else
    // No production activation path.
    (void)ep;
    return -1;
#endif
}

__attribute__((visibility("default")))
int snd_pcm_open(snd_pcm_t **pcm, const char *name, snd_pcm_stream_t stream, int mode)
{
    int saved_errno = errno;
    __typeof__(&snd_pcm_open) next = dlsym(RTLD_NEXT, "snd_pcm_open");
    if (!next || next == snd_pcm_open) {
        errno = saved_errno;
        return -ENOSYS;
    }

    char target[48];
    if (pcm && name && stream == SND_PCM_STREAM_PLAYBACK && !strncmp(name, "hw:", 3)) {
        struct ua_endpoint ep = {0};
        int dir = selection(&ep);
        if (dir >= 0) {
            ep.single_stable_usb = ua_confirm_endpoint(dir, &ep);
            close(dir);
            if (ua_should_use_plughw(name, stream, &ep)) {
                int n = snprintf(target, sizeof(target), "plughw:CARD=%s,DEV=0", ep.id);
                if (n > 0 && (size_t)n < sizeof(target))
                    name = target;
            }
        }
    }
    // Never retry a failed open with a possibly modified handle.
    errno = saved_errno;
    return next(pcm, name, stream, mode);
}
