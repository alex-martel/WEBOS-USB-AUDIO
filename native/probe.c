// Run as a separate process before changing any service configuration.
// The caller supplies the packaged hook and the target's mapped ALSA path.
#define _GNU_SOURCE
#define _FILE_OFFSET_BITS 64
#include <dlfcn.h>
#include <stdio.h>
#include <stdint.h>
#include <sys/auxv.h>
#include <sys/stat.h>
#include <sys/sysmacros.h>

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
        unsigned major_id, minor_id;
        unsigned long long inode;
        if (sscanf(line, "%lx-%lx %*s %*s %x:%x %llu",
                   &start, &end, &major_id, &minor_id, &inode) == 5 &&
            start <= address && address < end) {
            match = major(target.st_dev) == major_id &&
                    minor(target.st_dev) == minor_id && target.st_ino == inode;
            break;
        }
    }
    fclose(maps);
    return match;
}

int main(int argc, char **argv)
{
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
