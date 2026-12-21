// The C interface of macos/HarborEngine (src/ffi.rs), built by macos/scripts/build-engine.sh.
//
// One engine runs per process. No function here waits for work: answers and events arrive through
// the two callbacks, on the engine's own threads.
//
// The library may be missing: the package then builds all the same, harbor_engine_is_linked is
// false and nothing else here may be called.
#ifndef HARBOR_ENGINE_H
#define HARBOR_ENGINE_H

#include <stdbool.h>
#include <stdint.h>

#define HARBOR_ENGINE_OPTIONAL __attribute__((weak_import))

bool harbor_engine_is_linked(void);

// `json` is the answer when `ok`, otherwise a JSON string saying what went wrong.
// It is valid until the function returns.
typedef void (*harbor_engine_reply_fn)(void *_Nullable context, uint64_t id, bool ok,
                                       const char *_Nonnull json);

// `name` and `json` are valid until the function returns.
typedef void (*harbor_engine_event_fn)(void *_Nullable context, const char *_Nonnull name,
                                       const char *_Nonnull json);

// Starts the engine. Returns NULL, or a message to release with harbor_engine_free_string.
char *_Nullable harbor_engine_start(const char *_Nullable config, harbor_engine_reply_fn _Nonnull reply,
                                    harbor_engine_event_fn _Nonnull event, void *_Nullable context)
    HARBOR_ENGINE_OPTIONAL;

// Asks for `method` with a JSON object of arguments. True means `reply` is called with this `id`;
// false means the engine is not running.
bool harbor_engine_call(uint64_t id, const char *_Nullable method, const char *_Nullable args)
    HARBOR_ENGINE_OPTIONAL;

// True means `reply` is called with this `id` once everything is closed, and nothing comes after
// it; false means the engine is not running. A call still open by then will not be answered.
bool harbor_engine_stop(uint64_t id) HARBOR_ENGINE_OPTIONAL;

void harbor_engine_free_string(char *_Nullable string) HARBOR_ENGINE_OPTIONAL;

#endif
