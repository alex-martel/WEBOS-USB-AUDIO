// Only write inside the disposable guest prefix, never the host /run.
#include <sys/stat.h>
static void select_device(const char *decision)
{
    struct stat st;
    assert(stat("fixture/card2", &st) == 0);
    FILE *file = fopen("guest/run/ua-trial/selection", "w");
    assert(file);
    assert(fprintf(file, "2 DAC %lu %s\n", (unsigned long)st.st_ino, decision) > 0);
    assert(fclose(file) == 0);
}
