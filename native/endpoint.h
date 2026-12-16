#ifndef UA_ENDPOINT_H
#define UA_ENDPOINT_H

#include <alsa/asoundlib.h>
#include <stdbool.h>

// All flags default to false.  The caller must invalidate the selection on
// any identity change and confirm this is the sole USB playback endpoint.
struct ua_endpoint {
    bool enabled_for_endpoint;
    bool conversion_candidate;  // Supplied by the separate capability evaluator.
    bool single_stable_usb;
    unsigned card;
    const char *id;
    unsigned device;
    const char *inode;
};

#ifdef UA_TRIAL
int ua_selection(struct ua_endpoint *ep, char record[64]);
#endif

bool ua_matches_card(const char *name, const struct ua_endpoint *ep);

// A pure routing decision.  No PCM open, device discovery or configuration.
bool ua_should_use_plughw(const char *name, snd_pcm_stream_t stream,
                          const struct ua_endpoint *ep);

// Recheck the selected USB playback endpoint using a trusted asound directory.
// The caller owns the directory descriptor.  No result is cached.
bool ua_confirm_endpoint(int asound, const struct ua_endpoint *selection);
#endif
