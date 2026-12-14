#include "../endpoint.h"
#include <assert.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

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

int main(void)
{
    assert(mkdir("fixture", 0700) == 0 && chdir("fixture") == 0);
    int dir = open(".", O_DIRECTORY | O_RDONLY);
    assert(dir >= 0);
    struct ua_endpoint selected = {.card = 2, .id = "DAC", .enabled_for_endpoint = true};
    check(dir, &selected, false);
    assert(mkdir("card2", 0700) == 0);
    put("cards", CARDS);
    put("card2/id", "DAC\n");
    put("card2/stream0", "Playback:\n");
    check(dir, &selected, false);
    assert(mkdir("card2/pcm0p", 0700) == 0);
    assert(mkdir("card2/pcm0c", 0700) == 0);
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
    assert(rename("card2", "removed") == 0);
    check(dir, &selected, false);
    assert(rename("removed", "card2") == 0);
    assert(mkdir("replacement", 0700) == 0);
    put("replacement/id", "DAC\n");
    put("replacement/stream0", "Playback:\n");
    assert(mkdir("replacement/pcm0p", 0700) == 0);
    replace_card = true;
    check(dir, &selected, false);
    assert(!replace_card);
    assert(close(dir) == 0);
    printf("%u endpoint checks passed\n", checks);
    return 0;
}
