// SPDX-License-Identifier: CC0-1.0
#include "fluxion_id.h"
#include <stdlib.h>
#include <wasi/api.h>
void *fxi_web_alloc(size_t size) { return malloc(size ? size : 1); }
void fxi_web_free(void *pointer) { free(pointer); }
static int entropy(void *context, uint8_t *out, size_t size) {
    (void)context;
    return __wasi_random_get(out, size) != 0;
}
int fxi_web_uuid_random(fxi_uuid *out) { return fxi_uuid_random(out, entropy, NULL); }
int fxi_web_uuid_sortable(fxi_uuid *out, int64_t ms) {
    return fxi_uuid_sortable(out, entropy, NULL, ms);
}
int fxi_web_clock_next(fxi_clock *clock, fxi_uuid *out, int64_t ms) {
    return fxi_clock_next(clock, out, entropy, NULL, ms);
}
