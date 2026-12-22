#include "harbor_engine.h"

#include <stddef.h>

// build-engine.sh touches this file, so that the next build links the new library.
bool harbor_engine_is_linked(void) { return harbor_engine_start != NULL; }
