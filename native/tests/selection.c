// Only the fixture build accepts synthetic consent.  No user-supplied path.
#include "../endpoint.h"
#include <fcntl.h>
#include <stdlib.h>
#include <string.h>

int ua_fixture_selection(struct ua_endpoint *ep)
{
    const char *opt_in = getenv("UA_TEST_DEVICE");
    if (!opt_in || strcmp(opt_in, "DAC"))
        return -1;
    const char *decision = getenv("UA_TEST_DECISION");
    *ep = (struct ua_endpoint){.card = 2, .id = "DAC", .enabled_for_endpoint = true,
        .conversion_candidate = decision && !strcmp(decision, "conversionCandidate")};
    return open("fixture", O_DIRECTORY | O_RDONLY | O_NOFOLLOW | O_CLOEXEC);
}
