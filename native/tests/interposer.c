#include <alsa/asoundlib.h>
#include <assert.h>
#include <errno.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include "selection.h"

void fake_expect(snd_pcm_t **, const char *, snd_pcm_stream_t, int, int);
unsigned fake_calls(void);
static const char target[] = "plughw:CARD=DAC,DEV=0";

static void check(const char *name, snd_pcm_stream_t stream, const char *wanted, int status)
{
    snd_pcm_t *handle = NULL;
    fake_expect(&handle, wanted, stream, SND_PCM_NONBLOCK, status);
    errno = EDOM;
    int result = snd_pcm_open(&handle, name, stream, SND_PCM_NONBLOCK);
    assert(result == status && errno == EIO && handle && fake_calls() == 1);
}

static void *worker(void *arg)
{
    const char *name = arg;
    for (int i = 0; i < 20; ++i)
        check(name, SND_PCM_STREAM_PLAYBACK, name[0] == 'h' ? target : name, 0);
    return NULL;
}

int main(int argc, char **argv)
{
    const snd_pcm_stream_t play = SND_PCM_STREAM_PLAYBACK;
    select_device("");
    check("hw:2,0", play, "hw:2,0", 0);
    select_device("conversionCandidate extra");
    check("hw:2,0", play, "hw:2,0", 0);
    select_device("nativeSupported");
    check("hw:2,0", play, "hw:2,0", 0);
    select_device("conversionCandidate");
    assert(unlink("guest/run/ua-trial/selection") == 0);
    check("hw:2,0", play, "hw:2,0", 0);
    select_device("conversionCandidate");
    if (argc == 2 && !strcmp(argv[1], "disabled")) {
        // The build without a selection provider must ignore fixture consent.
        check("hw:2,0", play, "hw:2,0", -EBUSY);
        return 0;
    }
    assert(argc == 1);
    check("hw:2,0", play, target, 0);
    check("hw:DAC,0", play, target, -EBUSY);
    check("hw:CARD=DAC,DEV=0", play, target, -EINVAL);
    check("hw:2,0", SND_PCM_STREAM_CAPTURE, "hw:2,0", 0);
    check("hw:0,0", play, "hw:0,0", 0);
    check("hw:2,1", play, "hw:2,1", -ENODEV);
    check("plughw:2,0", play, "plughw:2,0", 0);
    check("hdmi:0", play, "hdmi:0", 0);
    assert(rename("fixture/card2", "fixture/gone") == 0);
    check("hw:2,0", play, "hw:2,0", -ENODEV);
    assert(rename("fixture/gone", "fixture/card2") == 0);
    // The endpoint fixture retained the original, identical DAC directory.
    assert(rename("fixture/card2", "fixture/current") == 0);
    assert(rename("fixture/old", "fixture/card2") == 0);
    check("hw:2,0", play, "hw:2,0", 0);
    FILE *session = fopen("guest/run/ua-trial/selection", "w");
    assert(session && fputs("session\n", session) >= 0 && fclose(session) == 0);
    check("hw:2,0", play, target, 0);
    assert(rename("fixture/card2", "fixture/old") == 0);
    assert(rename("fixture/current", "fixture/card2") == 0);
    pthread_t a, b;
    assert(pthread_create(&a, NULL, worker, "hw:2,0") == 0);
    assert(pthread_create(&b, NULL, worker, "default") == 0);
    assert(pthread_join(a, NULL) == 0 && pthread_join(b, NULL) == 0);
    puts("54 simulated PCM opens passed");
    return 0;
}
