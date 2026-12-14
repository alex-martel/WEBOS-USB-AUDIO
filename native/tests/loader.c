// Check the probe's versioned entry point under the Debian ARM loader.
#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

int main(int argc, char **argv)
{
    if (argc == 2 && !strcmp(argv[1], "hang")) {
        puts("waiting");
        fflush(stdout);
        for (;;) pause();
    }
    if (argc == 2 && !strcmp(argv[1], "skip")) {
        // No trial library is supplied.  A live process alone is insufficient.
        if (dlsym(RTLD_DEFAULT, "snd_pcm_open")) return 1;
        puts("unmapped");
        return 0;
    }
    if (argc != 1 || dlsym(RTLD_DEFAULT, "snd_pcm_open")) return 1;
    void *handle = dlopen("./probe.so", RTLD_NOW | RTLD_LOCAL);
    if (!handle) {
        fprintf(stderr, "%s\n", dlerror());
        return 1;
    }
    int (*probe)(const char *) = dlvsym(handle, "ua_probe", "UA_TEST_1");
    if (!probe || probe("arm") != 5 || dlsym(handle, "snd_pcm_open")) {
        fputs("Unexpected probe interface\n", stderr);
        return 1;
    }
    return dlclose(handle) != 0;
}
