#ifndef UA_ENDPOINT_H
#define UA_ENDPOINT_H

#include "eligibility.h"

// Recheck the selected USB playback endpoint using a trusted asound directory.
// The caller owns the directory descriptor.  No result is cached.
bool ua_confirm_endpoint(int asound, const struct ua_endpoint *selection);
#endif
