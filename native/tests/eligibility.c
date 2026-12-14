#include "../eligibility.h"
#include <stdio.h>
#include <stdlib.h>

static unsigned checks;

static void check(const char *name, snd_pcm_stream_t stream,
                  const struct ua_endpoint *ep, bool expected)
{
    ++checks;
    if (ua_should_use_plughw(name, stream, ep) != expected) {
        fprintf(stderr, "Unexpected routing for %s at check %u\n",
                name ? name : "(null)", checks);
        abort();
    }
}

int main(void)
{
    struct ua_endpoint ep = {
        .enabled_for_endpoint = true, .conversion_candidate = true, .single_stable_usb = true,
        .card = 2, .id = "Generic", .device = 0
    };
    const snd_pcm_stream_t playback = SND_PCM_STREAM_PLAYBACK;
    check("hw:2,0", playback, NULL, false);
    check("hw:0,0", playback, &(struct ua_endpoint){0}, false);
    const char *yes[] = {"hw:2,0", "hw:CARD=2,DEV=0", "hw:Generic,0", "hw:CARD=Generic,DEV=0"};
    const char *no[] = {NULL, "", "hw:", "hw:2", "hw:02,0", "hw:2,1", "hw:2,0,0",
        "hw:2,0 ", "hw:2,00", "hw:3,0", "hw:GenericX,0", "hw:CARD=Generic,DEV=1",
        "hw:999999999999999999999,0", "plughw:2,0", "default", "hdmi:2,0"};
    for (size_t i = 0; i < sizeof(yes)/sizeof(*yes); ++i) {
        struct ua_endpoint changed = ep;
        check(yes[i], playback, &ep, true);
        check(yes[i], SND_PCM_STREAM_CAPTURE, &ep, false);
        changed.enabled_for_endpoint = false;
        check(yes[i], playback, &changed, false);
        changed = ep;
        changed.single_stable_usb = false;
        check(yes[i], playback, &changed, false);
        changed = ep;
        changed.device = 1;
        check(yes[i], playback, &changed, false);
    }
    for (size_t i = 0; i < sizeof(no)/sizeof(*no); ++i)
        check(no[i], playback, &ep, false);

    ep.card = 3;
    check("hw:2,0", playback, &ep, false);
    ep.id = "Other";
    check("hw:Generic,0", playback, &ep, false);
    ep.enabled_for_endpoint = false;
    check("hw:Other,0", playback, &ep, false);
    ep.enabled_for_endpoint = true;
    ep.conversion_candidate = false;
    check("hw:Other,0", playback, &ep, false);
    ep.conversion_candidate = true;
    const char *bad_ids[] = {NULL, "", "3", "x,0", "../DAC", "0123456789abcdef"};
    for (size_t i = 0; i < sizeof(bad_ids)/sizeof(*bad_ids); ++i) {
        ep.id = bad_ids[i];
        check("hw:3,0", playback, &ep, false);
    }
    printf("%u ARM USB routing checks passed\n", checks);
    return 0;
}
