// Run as a separate process before changing any service configuration.
// The caller supplies the packaged hook and the target's mapped ALSA path.
#define _GNU_SOURCE
#define _FILE_OFFSET_BITS 64
#include <dlfcn.h>
#include <fcntl.h>
#include <poll.h>
#include <string.h>
#include <unistd.h>
#include <stdio.h>
#include <stdint.h>
#include <sys/auxv.h>
#include <sys/stat.h>

static void *load(const char *path)
{
    void *handle = dlopen(path, RTLD_NOW | RTLD_LOCAL);
    if (!handle)
        fprintf(stderr, "Cannot load %s.  %s\n", path, dlerror());
    return handle;
}

static int check_symbol(void *handle, const char *name)
{
    void *versioned = dlvsym(handle, name, "ALSA_0.9");
    if (versioned && versioned == dlsym(handle, name))
        return 1;
    fprintf(stderr, "Missing default ALSA_0.9 entry point for %s.\n", name);
    return 0;
}

// Match the mapping containing a known address to the kernel's reference
// to the service mapping.  A pathname can survive replacement of the file.
static int same_mapping(uintptr_t address, const char *service_mapping)
{
    struct stat target;
    if (!address || stat(service_mapping, &target))
        return 0;
    FILE *maps = fopen("/proc/self/maps", "r");
    if (!maps)
        return 0;
    char line[512];
    int match = 0;
    while (fgets(line, sizeof(line), maps)) {
        unsigned long start, end;
        if (sscanf(line, "%lx-%lx", &start, &end) == 2 &&
            start <= address && address < end) {
            char entry[sizeof("/proc/self/map_files/") + 4 * sizeof(start) + 1];
            struct stat self;
            snprintf(entry, sizeof(entry), "/proc/self/map_files/%lx-%lx", start, end);
            match = stat(entry, &self) == 0 && self.st_dev == target.st_dev &&
                    self.st_ino == target.st_ino;
            break;
        }
    }
    fclose(maps);
    return match;
}

int main(int argc, char **argv)
{
    if (argc == 2 && !strcmp(argv[1], "watch-input")) {
        struct pollfd input = { .fd = STDIN_FILENO, .events = POLLIN };
        int ready = poll(&input, 1, 5000);
        if (ready < 0)
            return 1;
        return ready ? 0 : 10;
    }
    if (argc == 3 && !strcmp(argv[1], "wake-watch")) {
        int fd = open(argv[2], O_WRONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC);
        struct stat st;
        if (fd < 0 || fstat(fd, &st) || !S_ISFIFO(st.st_mode))
            return 1;
        return write(fd, "\n", 1) == 1 ? 0 : 1;
    }
    if (argc != 3 && argc != 5)
        return 2;
    if (argc == 5 &&
        (!same_mapping(getauxval(AT_BASE), argv[3]) ||
         !same_mapping((uintptr_t)dlsym(RTLD_DEFAULT, "gnu_get_libc_version"), argv[4]))) {
        fputs("The probe and audio service loaders or C libraries differ.\n", stderr);
        return 1;
    }
    void *alsa = load(argv[2]);
    if (!alsa || !check_symbol(alsa, "snd_pcm_open") ||
        !check_symbol(alsa, "_snd_pcm_plug_open"))
        return 1;
    void *hook = load(argv[1]);
    return hook && check_symbol(hook, "snd_pcm_open") ? 0 : 1;
}
