// SPDX-License-Identifier: CC0-1.0
#include "fluxion_test.h"
#include "fluxion_id.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static uint64_t le64(const uint8_t *p) {
    uint64_t v = 0;
    for (size_t i = 0; i < 8; i++)
        v |= (uint64_t)p[i] << (8 * i);
    return v;
}
typedef struct entropy {
    uint8_t next;
    int fail;
} entropy;
static int random_bytes(void *ctx, uint8_t *out, size_t n) {
    entropy *e = ctx;
    if (e->fail)
        return 1;
    for (size_t i = 0; i < n; ++i)
        out[i] = e->next++;
    return 0;
}
static int fail_tail(void *context, uint8_t *out, size_t n) {
    unsigned *calls = context;
    memset(out, 0, n);
    return ++*calls == 2;
}
static void golden(void) {
    FILE *f = fopen("tests/fixtures/legacy_ids.bin", "rb");
    FX_REQUIRE(f);
    uint8_t header[8];
    FX_REQUIRE(fread(header, 1, 8, f) == 8);
    FX_REQUIRE(!memcmp(header, "FXID", 4));
    uint8_t name[1024];
    for (size_t j = 0; j < 1024; ++j)
        name[j] = (uint8_t)(j * 13 + 7);
    for (size_t i = 0; i < 1025; ++i) {
        uint8_t row[138], prefix[63], suffix[26];
        FX_REQUIRE(fread(row, 1, 138, f) == 138);
        fxi_uuid uuid, named;
        memcpy(uuid.bytes, row, 16);
        FX_REQUIRE(!fxi_uuid_from_name(&named, &uuid, name, i));
        FX_REQUIRE(!memcmp(named.bytes, row + 16, 16));
        FX_REQUIRE(fxi_uuid_hash(&uuid) == le64(row + 32));
        size_t n = i % 64;
        for (size_t j = 0; j < n; ++j)
            prefix[j] = (uint8_t)(j && j + 1 < n && j % 3 == 1 ? '_' : 'a' + (i + j) % 26);
        fxi_typeid typed;
        FX_REQUIRE(!fxi_typeid_init(&typed, prefix, n, &uuid));
        FX_REQUIRE(fxi_typeid_hash(&typed) == le64(row + 40));
        FX_REQUIRE(!fxi_base32_encode(suffix, 26, &uuid));
        FX_REQUIRE(!memcmp(suffix, row + 112, 26));
        for (size_t j = n; j < 63; ++j)
            FX_REQUIRE(typed.prefix_bytes[j] == 0);
    }
    FX_REQUIRE(fgetc(f) == EOF);
    fclose(f);
}
static void identifiers(void) {
    FX_REQUIRE(fxi_abi_version() == 1 && fxi_typeid_size() == 80);
    fxi_uuid uuid = {{0}}, before = uuid;
    size_t n = 123;
    uint8_t out[90];
    memset(out, 0xcc, sizeof(out));
    FX_REQUIRE(fxi_uuid_parse(&uuid, NULL, 0) == FXI_INVALID_LENGTH);
    FX_REQUIRE(!memcmp(&uuid, &before, 16));
    FX_REQUIRE(fxi_uuid_parse(&uuid, (const uint8_t *)"f", 1) == FXI_INVALID_LENGTH);
    FX_REQUIRE(!memcmp(&uuid, &before, 16));
    FX_REQUIRE(fxi_uuid_parse(&uuid, NULL, 1) == FXI_INVALID_ARGUMENT);
    FX_REQUIRE(fxi_uuid_parse(&uuid, (const uint8_t *)"fffffffffffffffffffffffffffffffff", 33) ==
            FXI_INVALID_LENGTH);
    FX_REQUIRE(
        !fxi_uuid_parse(&uuid, (const uint8_t *)"URN:UUID:{6BA7B8109DAD11D180B400C04FD430C8}", 43));
    fxi_uuid named;
    FX_REQUIRE(!fxi_uuid_from_name(&named, &uuid, (const uint8_t *)"www.example.com", 15));
    FX_REQUIRE(!fxi_uuid_format(out, sizeof(out), &named, 0, 0, &n));
    FX_REQUIRE(n == 36 && !memcmp(out, "2ed6657d-e927-568b-95e1-2665a8aea6a2", 36));
    memset(out, 0xcc, sizeof(out));
    n = 123;
    FX_REQUIRE(fxi_uuid_format(out, 35, &named, 0, 0, &n) == FXI_NO_SPACE);
    FX_REQUIRE(n == 123 && out[0] == 0xcc);
    /* All fixed-size conversions allow input and output to share storage. */
    union {
        fxi_uuid id;
        uint8_t bytes[90];
    } overlap;
    overlap.id = named;
    FX_REQUIRE(!fxi_uuid_format(overlap.bytes, sizeof(overlap.bytes), &overlap.id, 0, 0, &n));
    FX_REQUIRE(!memcmp(overlap.bytes, "2ed6657d-e927-568b-95e1-2665a8aea6a2", 36));
    uint8_t suffix[26];
    FX_REQUIRE(!fxi_base32_encode(suffix, 26, &named));
    overlap.id = named;
    FX_REQUIRE(!fxi_base32_encode(overlap.bytes, 26, &overlap.id));
    FX_REQUIRE(!memcmp(overlap.bytes, suffix, 26));
    entropy e = {0, 0};
    FX_REQUIRE(!fxi_uuid_random(&uuid, random_bytes, &e));
    FX_REQUIRE(uuid.bytes[6] == 0x46 && uuid.bytes[8] == 0x88);
    FX_REQUIRE(fxi_uuid_version(&uuid) == 4 && fxi_uuid_variant(&uuid) == 1);
    before = uuid;
    e.fail = 1;
    FX_REQUIRE(fxi_uuid_random(&uuid, random_bytes, &e) == FXI_ENTROPY);
    FX_REQUIRE(!memcmp(&uuid, &before, 16));
    e.fail = 0;
    fxi_clock clock;
    fxi_clock_init(&clock);
    FX_REQUIRE(!fxi_clock_next(&clock, &uuid, random_bytes, &e, -100));
    int64_t ms;
    FX_REQUIRE(!fxi_uuid_timestamp(&uuid, &ms) && ms == 0);
    for (size_t i = 0; i < 12000; ++i) {
        before = uuid;
        FX_REQUIRE(!fxi_clock_next(&clock, &uuid, random_bytes, &e, (int64_t)(i % 90) - 99));
        FX_REQUIRE(fxi_uuid_compare(&before, &uuid) < 0);
    }
    fxi_clock initial;
    fxi_clock_init(&initial);
    fxi_clock snapshot = initial;
    unsigned calls = 0;
    before = uuid;
    FX_REQUIRE(fxi_clock_next(&initial, &uuid, fail_tail, &calls, 12345) == FXI_ENTROPY);
    FX_REQUIRE(calls == 2 && !memcmp(&initial, &snapshot, sizeof(initial)) &&
            !memcmp(&uuid, &before, 16));
    fxi_clock old = clock;
    e.fail = 1;
    before = uuid;
    FX_REQUIRE(fxi_clock_next(&clock, &uuid, random_bytes, &e, 100000) == FXI_ENTROPY);
    FX_REQUIRE(!memcmp(&old, &clock, sizeof(clock)) && !memcmp(&uuid, &before, 16));
    clock.last_ms = (int64_t)FXI_MAX_TIMESTAMP;
    clock.counter = 4095;
    e.fail = 0;
    old = clock;
    FX_REQUIRE(fxi_clock_next(&clock, &uuid, random_bytes, &e, INT64_MAX) == FXI_EXHAUSTED);
    FX_REQUIRE(!memcmp(&old, &clock, sizeof(clock)) && !memcmp(&uuid, &before, 16));
    FX_REQUIRE(!fxi_uuid_sortable(&uuid, random_bytes, &e, INT64_MAX));
    FX_REQUIRE(!fxi_uuid_timestamp(&uuid, &ms) && (uint64_t)ms == FXI_MAX_TIMESTAMP);
    FX_REQUIRE(fxi_uuid_counted(&uuid, before.bytes, 0, 4096) == FXI_INVALID_ARGUMENT);
    fxi_typeid typed;
    FX_REQUIRE(!fxi_typeid_init(&typed, (const uint8_t *)"asset", 5, &uuid));
    fxi_typeid saved = typed;
    FX_REQUIRE(fxi_typeid_init(&typed, (const uint8_t *)"_asset", 6, &uuid) == FXI_INVALID_PREFIX);
    FX_REQUIRE(!memcmp(&saved, &typed, 80));
    FX_REQUIRE(!fxi_typeid_format(out, 90, &typed, &n));
    FX_REQUIRE(fxi_typeid_parse_kind(&typed, out, n, (const uint8_t *)"other", 5) == FXI_WRONG_PREFIX);
    FX_REQUIRE(!memcmp(&saved, &typed, 80));
    FX_REQUIRE(!fxi_typeid_parse_kind(&typed, out, n, (const uint8_t *)"asset", 5));
    FX_REQUIRE(!fxi_typeid_compare(&typed, &saved));
    FX_REQUIRE(fxi_base32_decode(&uuid, (const uint8_t *)"80000000000000000000000000", 26) ==
            FXI_SUFFIX_OVERFLOW);
    FX_REQUIRE(fxi_base32_decode(&uuid, (const uint8_t *)"0000000000000000000000000I", 26) ==
            FXI_INVALID_CHARACTER);
    FX_REQUIRE(!fxi_handle_format(out, 90, fxi_handle_make(UINT32_MAX, UINT32_MAX), &n));
    FX_REQUIRE(n == 22 && !memcmp(out, "#4294967295v4294967295", 22));
}
static void handles(void) {
    fxi_slot slots[128];
    fxi_table t;
    fxi_table_init(&t, slots, 128);
    uint64_t handles[128] = {0};
    uint32_t state = 42;
    for (size_t step = 0; step < 40000; ++step) {
        state = state * 1664525 + 1013904223;
        size_t i = state % 128;
        if (state & 256) {
            if (handles[i]) {
                uint64_t h = handles[i];
                FX_REQUIRE(!fxi_table_remove(&t, h));
                FX_REQUIRE(!fxi_table_contains(&t, h));
                FX_REQUIRE(fxi_table_remove(&t, h) == FXI_NOT_FOUND);
                handles[i] = 0;
            }
        } else if (!handles[i])
            FX_REQUIRE(!fxi_table_add(&t, &handles[i]));
        size_t count = 0;
        for (size_t j = 0; j < 128; ++j)
            if (handles[j]) {
                ++count;
                FX_REQUIRE(fxi_table_contains(&t, handles[j]));
            }
        FX_REQUIRE(count == t.live);
    }
    size_t cursor = 0, count = 0;
    uint64_t h;
    while (fxi_table_next(&t, &cursor, &h) == 0) {
        FX_REQUIRE(fxi_table_contains(&t, h));
        ++count;
    }
    FX_REQUIRE(count == t.live);
    FX_REQUIRE(!fxi_table_clear(&t));
    for (size_t j = 0; j < 128; ++j)
        FX_REQUIRE(!fxi_table_contains(&t, handles[j]));
    FX_REQUIRE(t.live == 0);
    FX_REQUIRE(!fxi_table_add(&t, &h));
    FX_REQUIRE(fxi_handle_index(h) == 0);
    slots[0].generation = UINT32_MAX;
    h = fxi_handle_make(0, UINT32_MAX);
    FX_REQUIRE(!fxi_table_remove(&t, h));
    FX_REQUIRE(!fxi_table_add(&t, &h));
    FX_REQUIRE(fxi_handle_generation(h) == 1);
    fxi_table empty;
    fxi_table_init(&empty, NULL, 0);
    h = 99;
    FX_REQUIRE(fxi_table_add(&empty, &h) == FXI_NO_SPACE && h == 99 && empty.count == 0);
    FX_REQUIRE(!fxi_table_clear(&empty));
    empty.occupied_offset = empty.next_offset;
    FX_REQUIRE(fxi_table_add(&empty, &h) == FXI_INVALID_ARGUMENT);
}
int main(void) {
    golden();
    identifiers();
    handles();
return fx_test_result("C ID: golden vectors, UUID/TypeID errors, clock and 40000 handle operations");
}
