// SPDX-License-Identifier: MIT OR Apache-2.0
#include "fluxion_id.h"
#include <stdlib.h>
#include <wasi/api.h>
void *fx_id_web_alloc(size_t size) { return malloc(size ? size : 1); }
void fx_id_web_free(void *pointer) { free(pointer); }
static int entropy(void *context, uint8_t *out, size_t size) {
    (void)context;
    return __wasi_random_get(out, size) != 0;
}
int fx_id_web_uuid_random(fx_id_uuid *out) { return fx_id_uuid_random(out, entropy, NULL); }
int fx_id_web_uuid_sortable(fx_id_uuid *out, int64_t ms) {
    return fx_id_uuid_sortable(out, entropy, NULL, ms);
}
int fx_id_web_clock_next(fx_id_clock *clock, fx_id_uuid *out, int64_t ms) {
    return fx_id_clock_next(clock, out, entropy, NULL, ms);
}
