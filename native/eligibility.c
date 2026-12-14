#include "eligibility.h"
#include <stdio.h>
#include <string.h>

static bool matches_card(const char *name, const struct ua_endpoint *ep)
{
    // Construct only canonical hw names.  Reject numeric IDs to avoid
    // confusing a card ID with another card's index.
    static const char allowed[] =
        "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-";
    const char *id = ep->id;
    if (!name || !id || !*id || strnlen(id, 16) == 16 ||
        id[strspn(id, allowed)] || !id[strspn(id, "0123456789")])
        return false;

    char index[16], short_name[32], long_name[48];
    snprintf(index, sizeof(index), "%u", ep->card);
    const char *keys[] = {id, index};
    for (size_t i = 0; i < 2; ++i) {
        snprintf(short_name, sizeof(short_name), "hw:%s,0", keys[i]);
        snprintf(long_name, sizeof(long_name), "hw:CARD=%s,DEV=0", keys[i]);
        if (!strcmp(name, short_name) || !strcmp(name, long_name))
            return true;
    }
    return false;
}

bool ua_should_use_plughw(const char *name, snd_pcm_stream_t stream,
                          const struct ua_endpoint *ep)
{
    return ep && ep->enabled_for_endpoint && ep->conversion_candidate && ep->single_stable_usb &&
           stream == SND_PCM_STREAM_PLAYBACK && ep->device == 0 &&
           matches_card(name, ep);
}
