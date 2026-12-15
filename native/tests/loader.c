// Baseline for the isolated failure tests.  No hook may be active.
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
    void *handle = dlopen("./companion.so", RTLD_NOW | RTLD_LOCAL);
    if (!handle) {
        fprintf(stderr, "%s\n", dlerror());
        return 1;
    }
    if (!dlsym(handle, "cos") || dlsym(handle, "snd_pcm_open")) return 1;
    return dlclose(handle) != 0;
}
