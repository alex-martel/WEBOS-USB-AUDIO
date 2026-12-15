#include "endpoint.h"
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

// Proc files can report zero size.  Require EOF within the bound and a
// complete last line.  On an error or partial sample leave audio alone.
static bool read_lines(int dir, const char *name, char *out, size_t capacity)
{
    int fd = openat(dir, name, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK);
    if (fd < 0)
        return false;
    size_t used = 0;
    while (used < capacity) {
        ssize_t n = read(fd, out + used, capacity - used);
        if (n < 0) {
            close(fd);
            return false;
        }
        if (!n)
            break;
        used += (size_t)n;
    }
    close(fd);
    if (!used || used == capacity || out[used - 1] != '\n' || memchr(out, 0, used))
        return false;
    out[used] = 0;
    return true;
}

#ifdef UA_TRIAL
// The root-only trial directory holds one complete, revocable decision.
// Keep the strings in caller storage for the duration of this open.
int ua_selection(struct ua_endpoint *ep, char record[64])
{
    if (!read_lines(AT_FDCWD, "/run/ua-trial/selection", record, 64))
        return -1;
    char *rest = record, *card = strsep(&rest, " ");
    ep->id = strsep(&rest, " ");
    ep->inode = strsep(&rest, " ");
    if (!rest || strcmp(rest, "conversionCandidate\n") ||
        !*card || strlen(card) > 3 || card[strspn(card, "0123456789")] ||
        (card[0] == '0' && card[1]))
        return -1;
    for (; *card; ++card)
        ep->card = ep->card * 10 + (unsigned)(*card - '0');
    ep->enabled_for_endpoint = true;
    ep->conversion_candidate = true;
    return open("/proc/asound", O_DIRECTORY | O_RDONLY | O_NOFOLLOW | O_CLOEXEC);
}
#endif

static bool sole_usb(int asound, const struct ua_endpoint *ep)
{
    char cards[4096], index[16];
    if (!read_lines(asound, "cards", cards, sizeof(cards)))
        return false;
    snprintf(index, sizeof(index), "%u", ep->card);
    bool found = false;
    char *rest = cards, *line;
    while ((line = strsep(&rest, "\n"))) {
        line += strspn(line, " \t");
        size_t digits = strspn(line, "0123456789");
        if (!digits) {
            if (strstr(line, "USB-Audio"))
                return false;
            continue;
        }
        char *id = line + digits;
        id += strspn(id, " \t");
        char *end = strstr(id, "]: ");
        if (id[0] != '[' || !end)
            return false;
        if (strncmp(end + 3, "USB-Audio", 9))
            continue;
        if (found || strncmp(end + 3, "USB-Audio - ", 12) ||
            digits != strlen(index) || strncmp(line, index, digits))
            return false;
        ++id;
        while (end > id && end[-1] == ' ')
            --end;
        *end = 0;
        if (strcmp(id, ep->id))
            return false;
        found = true;
    }
    return found;
}

static bool single_playback(int dir)
{
    int fd = openat(dir, ".", O_RDONLY | O_DIRECTORY | O_CLOEXEC);
    if (fd < 0)
        return false;
    DIR *entries = fdopendir(fd);
    if (!entries) {
        close(fd);
        return false;
    }
    bool stream = false, playback = false, valid = true;
    for (;;) {
        errno = 0;
        struct dirent *entry = readdir(entries);
        if (!entry) {
            valid = errno == 0;
            break;
        }
        const char *name = entry->d_name;
        if (!strcmp(name, "stream0"))
            stream = true;
        else if (!strcmp(name, "pcm0p"))
            playback = true;
        else if (!strncmp(name, "stream", 6) ||
                 (!strncmp(name, "pcm", 3) && name[strlen(name) - 1] == 'p')) {
            valid = false;
            break;
        }
    }
    closedir(entries);
    struct stat info;
    return valid && stream && playback &&
           fstatat(dir, "pcm0p", &info, AT_SYMLINK_NOFOLLOW) == 0 && S_ISDIR(info.st_mode) &&
           fstatat(dir, "stream0", &info, AT_SYMLINK_NOFOLLOW) == 0 && S_ISREG(info.st_mode);
}

bool ua_confirm_endpoint(int asound, const struct ua_endpoint *ep)
{
    if (!ep || !ep->enabled_for_endpoint || ep->device || !ep->id ||
        !*ep->id || strnlen(ep->id, 16) == 16)
        return false;

    char card[24], id[17], again[17];
    snprintf(card, sizeof(card), "card%u", ep->card);
    int dir = openat(asound, card, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (dir < 0)
        return false;
    struct stat before, after;
    bool ok = fstat(dir, &before) == 0 && sole_usb(asound, ep) &&
              read_lines(dir, "id", id, sizeof(id)) &&
              strlen(id) == strlen(ep->id) + 1 && !memcmp(id, ep->id, strlen(ep->id)) &&
              single_playback(dir) && sole_usb(asound, ep) &&
              read_lines(dir, "id", again, sizeof(again)) && !strcmp(id, again) &&
              single_playback(dir) && fstatat(asound, card, &after, AT_SYMLINK_NOFOLLOW) == 0 &&
              before.st_dev == after.st_dev && before.st_ino == after.st_ino;
    if (ok && ep->inode) {
        char inode[24];
        snprintf(inode, sizeof(inode), "%lu", (unsigned long)before.st_ino);
        ok = !strcmp(ep->inode, inode);
    }
    close(dir);
    return ok;
}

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
