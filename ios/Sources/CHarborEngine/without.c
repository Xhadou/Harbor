#include "harbor_engine.h"

// The phone has no Rust helpers. These say so, and keep the shared Swift side linking.
bool harbor_engine_is_linked(void) { return false; }

char *harbor_engine_start(const char *config, harbor_engine_reply_fn reply, harbor_engine_event_fn event, void *context) {
    (void)config; (void)reply; (void)event; (void)context;
    return 0;
}

bool harbor_engine_call(uint64_t id, const char *method, const char *args) {
    (void)id; (void)method; (void)args;
    return false;
}

bool harbor_engine_stop(uint64_t id) { (void)id; return false; }

void harbor_engine_free_string(char *string) { (void)string; }
