// Observe what reached the ARM child, independently of the ticket decision.
#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

int main(int argc, char **argv)
{
    const char *preload = getenv("LD_PRELOAD");
    const char *marker = getenv("UA_TEST_MARKER");
    if (argc != 3 || strcmp(argv[0], "./loader") ||
        strcmp(argv[1], "two words") || strcmp(argv[2], "") ||
        !marker || strcmp(marker, "keep this") || !preload ||
        !dlsym(RTLD_DEFAULT, "cos")) return 1;

    int trial = dlsym(RTLD_DEFAULT, "snd_pcm_open") != NULL;
    if (strcmp(preload, trial ? "./companion.so:./hook.so" : "./companion.so"))
        return 1; // Includes a loader silently ignoring a missing trial library.
    puts(trial ? "trial" : "stock");
    fflush(stdout);
    if (trial && getenv("UA_TEST_HANG"))
        for (;;) pause();
    return 0;
}
