#include "../endpoint.h"
#include <assert.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#define STREAM "Playback:\n  Interface 1\n    Altset 1\n    Format: S24_3LE\n    Channels: 2\n    Rates: 48000\n"
#define CARDS " 0 [TV ]: lg - speaker\n 2 [DAC  ]: USB-Audio - Test device\n"
static unsigned checks;
static bool replace_card;

// Test-only linker wrapper.  Replace the card after reading its ID, keeping
// the old descriptor valid and the new card number and ID identical.
ssize_t __real_read(int fd, void *buf, size_t n);
ssize_t __wrap_read(int fd, void *buf, size_t n)
{
    ssize_t result = __real_read(fd, buf, n);
    if (replace_card && result == 4 && !memcmp(buf, "DAC\n", 4)) {
        replace_card = false;
        assert(rename("card2", "old") == 0);
        assert(rename("replacement", "card2") == 0);
    }
    return result;
}

static void put(const char *path, const char *text)
{
    FILE *file = fopen(path, "w");
    assert(file && fputs(text, file) >= 0 && fclose(file) == 0);
}

static void check(int dir, const struct ua_endpoint *ep, bool expected)
{
    ++checks;
    if (ua_confirm_endpoint(dir, ep) != expected) {
        fprintf(stderr, "Endpoint check %u failed\n", checks);
        abort();
    }
}

static unsigned routing_checks;

static void route(const char *name, snd_pcm_stream_t stream,
                  const struct ua_endpoint *ep, bool expected)
{
    ++routing_checks;
    if (ua_should_use_plughw(name, stream, ep) != expected) {
        fprintf(stderr, "Unexpected routing for %s at check %u\n",
                name ? name : "(null)", routing_checks);
        abort();
    }
}

static void test_routing(void)
{
    struct ua_endpoint ep = {
        .enabled_for_endpoint = true, .conversion_candidate = true, .single_stable_usb = true,
        .card = 2, .id = "Generic", .device = 0
    };
    const snd_pcm_stream_t playback = SND_PCM_STREAM_PLAYBACK;
    route("hw:2,0", playback, NULL, false);
    route("hw:0,0", playback, &(struct ua_endpoint){0}, false);
    const char *yes[] = {"hw:2,0", "hw:CARD=2,DEV=0", "hw:Generic,0", "hw:CARD=Generic,DEV=0"};
    const char *no[] = {NULL, "", "hw:", "hw:2", "hw:02,0", "hw:2,1", "hw:2,0,0",
        "hw:2,0 ", "hw:2,00", "hw:3,0", "hw:GenericX,0", "hw:CARD=Generic,DEV=1",
        "hw:999999999999999999999,0", "plughw:2,0", "default", "hdmi:2,0"};
    for (size_t i = 0; i < sizeof(yes)/sizeof(*yes); ++i) {
        struct ua_endpoint changed = ep;
        route(yes[i], playback, &ep, true);
        route(yes[i], SND_PCM_STREAM_CAPTURE, &ep, false);
        changed.enabled_for_endpoint = false;
        route(yes[i], playback, &changed, false);
        changed = ep;
        changed.single_stable_usb = false;
        route(yes[i], playback, &changed, false);
        changed = ep;
        changed.device = 1;
        route(yes[i], playback, &changed, false);
    }
    for (size_t i = 0; i < sizeof(no)/sizeof(*no); ++i)
        route(no[i], playback, &ep, false);

    ep.card = 3;
    route("hw:2,0", playback, &ep, false);
    ep.id = "Other";
    route("hw:Generic,0", playback, &ep, false);
    ep.enabled_for_endpoint = false;
    route("hw:Other,0", playback, &ep, false);
    ep.enabled_for_endpoint = true;
    ep.conversion_candidate = false;
    route("hw:Other,0", playback, &ep, false);
    ep.conversion_candidate = true;
    const char *bad_ids[] = {NULL, "", "3", "x,0", "../DAC", "0123456789abcdef"};
    for (size_t i = 0; i < sizeof(bad_ids)/sizeof(*bad_ids); ++i) {
        ep.id = bad_ids[i];
        route("hw:3,0", playback, &ep, false);
    }
    printf("%u ARM USB routing checks passed\n", routing_checks);
}

int main(void)
{
    test_routing();
    assert(mkdir("fixture", 0700) == 0 && chdir("fixture") == 0);
    int dir = open(".", O_DIRECTORY | O_RDONLY);
    assert(dir >= 0);
    struct ua_endpoint selected = {.card = 2, .id = "DAC", .enabled_for_endpoint = true};
    check(dir, &selected, false);
    assert(mkdir("card2", 0700) == 0);
    put("cards", CARDS);
    put("card2/id", "DAC\n");
    put("card2/stream0", STREAM);
    check(dir, &selected, false);
    assert(mkdir("card2/pcm0p", 0700) == 0);
    assert(mkdir("card2/pcm0c", 0700) == 0);
    check(dir, &selected, true);
    put("card2/stream0", STREAM "    Altset 2\n    Format: S16_LE\n    Channels: 2\n    Rates: 48000\n");
    check(dir, &selected, false);
    put("card2/stream0", STREAM "Capture:\n    Format: S16_LE\n");
    check(dir, &selected, true);
    check(dir, NULL, false);
    selected.enabled_for_endpoint = false;
    check(dir, &selected, false);
    selected.enabled_for_endpoint = true;
    selected.device = 1;
    check(dir, &selected, false);
    selected.device = 0;
    selected.card = 3;
    check(dir, &selected, false);
    selected.card = 2;
    selected.id = "Other";
    check(dir, &selected, false);
    selected.id = "DAC";
    put("card2/stream1", "");
    check(dir, &selected, false);
    assert(unlink("card2/stream1") == 0);
    assert(mkdir("card2/pcm1p", 0700) == 0);
    check(dir, &selected, false);
    assert(rmdir("card2/pcm1p") == 0);
    put("card2/id", "DAC");
    check(dir, &selected, false);
    put("card2/id", "Other\n");
    check(dir, &selected, false);
    assert(unlink("card2/id") == 0);
    assert(symlink("../cards", "card2/id") == 0);
    check(dir, &selected, false);
    assert(unlink("card2/id") == 0);
    put("card2/id", "DAC\n");
    const char *bad[] = {"", "2 [DAC]: internal - audio\n", "3 [DAC]: USB-Audio - DAC\n",
        "2 [DAC]: USB-Audio - DAC", CARDS " 3 [USB]: USB-Audio - second\n",
        CARDS " 2 [DAC]: USB-Audio - duplicate\n", CARDS "bad USB-Audio\n"};
    for (size_t i = 0; i < sizeof(bad)/sizeof(*bad); ++i) {
        put("cards", bad[i]);
        check(dir, &selected, false);
    }
    char oversized[4200];
    memset(oversized, 'a', sizeof(oversized));
    memcpy(oversized, CARDS, strlen(CARDS));
    oversized[sizeof(oversized) - 2] = '\n';
    oversized[sizeof(oversized) - 1] = 0;
    put("cards", oversized);
    check(dir, &selected, false);
    put("cards", CARDS);
    check(dir, &selected, true);
    char extra[32];
    for (unsigned i = 0; i < 65; ++i) {
        snprintf(extra, sizeof(extra), "card2/extra%u", i);
        put(extra, "");
    }
    check(dir, &selected, false);
    for (unsigned i = 0; i < 65; ++i) {
        snprintf(extra, sizeof(extra), "card2/extra%u", i);
        assert(unlink(extra) == 0);
    }
    assert(rename("card2", "removed") == 0);
    check(dir, &selected, false);
    assert(rename("removed", "card2") == 0);
    assert(mkdir("replacement", 0700) == 0);
    put("replacement/id", "DAC\n");
    put("replacement/stream0", STREAM);
    assert(mkdir("replacement/pcm0p", 0700) == 0);
    replace_card = true;
    check(dir, &selected, false);
    assert(!replace_card);
    assert(close(dir) == 0);
    printf("%u endpoint checks passed\n", checks);
    return 0;
}
