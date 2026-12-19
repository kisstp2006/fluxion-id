// SPDX-License-Identifier: MIT OR Apache-2.0
#ifndef FLUXION_ID_H
#define FLUXION_ID_H
#include <stdint.h>
#include <stddef.h>
#include "fluxion_basics.h"

#if !defined(FX_ID_SHARED)
# define FX_ID_API
#elif defined(FX_ID_BUILD)
# define FX_ID_API FX_EXPORT
#else
# define FX_ID_API FX_IMPORT
#endif
#ifdef __cplusplus
extern "C" {
#endif
#define FX_ID_ABI_VERSION 1u
#define FX_ID_UUID_TEXT 36u
#define FX_ID_TYPEID_TEXT 90u
#define FX_ID_END UINT32_MAX
#define FX_ID_MAX_TIMESTAMP UINT64_C(0xFFFFFFFFFFFF)
typedef enum fx_id_status {
    FX_ID_OK = 0,
    FX_ID_INVALID_ARGUMENT = 1,
    FX_ID_INVALID_CHARACTER = 2,
    FX_ID_INVALID_LENGTH = 3,
    FX_ID_NO_SPACE = 4,
    FX_ID_PREFIX_TOO_LONG = 5,
    FX_ID_INVALID_PREFIX = 6,
    FX_ID_INVALID_SUFFIX = 7,
    FX_ID_SUFFIX_OVERFLOW = 8,
    FX_ID_WRONG_PREFIX = 9,
    FX_ID_ENTROPY = 10,
    FX_ID_EXHAUSTED = 11,
    FX_ID_NOT_FOUND = 12
} fx_id_status;
typedef struct fx_id_uuid {
    uint8_t bytes[16];
} fx_id_uuid;
typedef struct fx_id_typeid {
    uint8_t prefix_bytes[63], prefix_len;
    fx_id_uuid uuid;
} fx_id_typeid;
typedef struct fx_id_clock {
    int64_t last_ms;
    uint32_t counter, reserved;
} fx_id_clock;
/* Fill every requested byte. Nonzero reports failure; output/state remain unchanged. */
typedef int (*fx_id_random_fn)(void *context, uint8_t *out, size_t length);
typedef struct fx_id_slot {
    uint32_t generation, next_free, occupied;
} fx_id_slot;
/* Caller owns storage and values. Offsets describe three distinct u32 metadata fields.
   Storage may move between calls; reconstruct/update this view after growing it.
   Value construction/destruction belongs to the caller; the C core only manages handles. */
typedef struct fx_id_table {
    void *slots;
    size_t capacity, count, stride, generation_offset, next_offset, occupied_offset, live;
    uint32_t first_free;
} fx_id_table;
FX_ID_API uint32_t fx_id_abi_version(void);
FX_ID_API size_t fx_id_typeid_size(void);
FX_ID_API int fx_id_uuid_parse(fx_id_uuid *out, const uint8_t *text, size_t length);
/* style: 0 dashed, 1 compact, 2 urn. No trailing NUL is written. */
FX_ID_API int fx_id_uuid_format(uint8_t *out, size_t capacity, const fx_id_uuid *id, uint32_t upper,
                            uint32_t style, size_t *written);
FX_ID_API int fx_id_uuid_random(fx_id_uuid *out, fx_id_random_fn random, void *context);
FX_ID_API int fx_id_uuid_sortable(fx_id_uuid *out, fx_id_random_fn random, void *context, int64_t unix_ms);
FX_ID_API int fx_id_uuid_counted(fx_id_uuid *out, const uint8_t tail[8], int64_t unix_ms,
                             uint32_t counter);
FX_ID_API void fx_id_clock_init(fx_id_clock *clock);
FX_ID_API int fx_id_clock_next(fx_id_clock *clock, fx_id_uuid *out, fx_id_random_fn random, void *context,
                           int64_t unix_ms);
FX_ID_API int fx_id_uuid_from_name(fx_id_uuid *out, const fx_id_uuid *namespace_id, const uint8_t *name,
                               size_t length);
FX_ID_API uint32_t fx_id_uuid_version(const fx_id_uuid *id);
/* ncs=0, RFC=1, Microsoft=2, reserved=3. Timestamp returns NOT_FOUND for non-v7. */
FX_ID_API uint32_t fx_id_uuid_variant(const fx_id_uuid *id);
FX_ID_API int fx_id_uuid_timestamp(const fx_id_uuid *id, int64_t *milliseconds);
FX_ID_API int fx_id_uuid_compare(const fx_id_uuid *a, const fx_id_uuid *b);
FX_ID_API uint64_t fx_id_uuid_hash(const fx_id_uuid *id);
FX_ID_API int fx_id_base32_encode(uint8_t *out, size_t capacity, const fx_id_uuid *id);
FX_ID_API int fx_id_base32_decode(fx_id_uuid *out, const uint8_t *text, size_t length);
FX_ID_API int fx_id_prefix_check(const uint8_t *prefix, size_t length);
FX_ID_API int fx_id_typeid_init(fx_id_typeid *out, const uint8_t *prefix, size_t length,
                            const fx_id_uuid *uuid);
FX_ID_API int fx_id_typeid_parse(fx_id_typeid *out, const uint8_t *text, size_t length);
FX_ID_API int fx_id_typeid_parse_kind(fx_id_typeid *out, const uint8_t *text, size_t length,
                                  const uint8_t *prefix, size_t prefix_length);
FX_ID_API int fx_id_typeid_format(uint8_t *out, size_t capacity, const fx_id_typeid *id, size_t *written);
FX_ID_API int fx_id_typeid_has_prefix(const fx_id_typeid *id, const uint8_t *prefix, size_t length);
FX_ID_API int fx_id_typeid_compare(const fx_id_typeid *a, const fx_id_typeid *b);
FX_ID_API uint64_t fx_id_typeid_hash(const fx_id_typeid *id);
FX_ID_API uint64_t fx_id_handle_make(uint32_t index, uint32_t generation);
FX_ID_API uint32_t fx_id_handle_index(uint64_t handle);
FX_ID_API uint32_t fx_id_handle_generation(uint64_t handle);
FX_ID_API int fx_id_handle_format(uint8_t *out, size_t capacity, uint64_t handle, size_t *written);
FX_ID_API void fx_id_table_init(fx_id_table *table, fx_id_slot *slots, size_t capacity);
/* NO_SPACE asks the caller to grow storage. No mutation on error. */
FX_ID_API int fx_id_table_add(fx_id_table *table, uint64_t *handle);
FX_ID_API int fx_id_table_contains(const fx_id_table *table, uint64_t handle);
FX_ID_API int fx_id_table_remove(fx_id_table *table, uint64_t handle);
FX_ID_API int fx_id_table_clear(fx_id_table *table);
FX_ID_API int fx_id_table_next(const fx_id_table *table, size_t *cursor, uint64_t *handle);
#if defined(__GNUC__) || defined(__clang__)
#define FX_ID_COPY4(to, from) __builtin_memcpy((to), (from), 4)
#else
#include <string.h>
#define FX_ID_COPY4(to, from) memcpy((to), (from), 4)
#endif
/* The table calls for a table known to be well formed - what a binding that
   keeps its own table so asks on every call, inline, without checking the
   table again each time. Each checked call is its unchecked one after that
   check, with the same results and the same errors otherwise. */
static FX_ALWAYS_INLINE uint32_t fx_id_table_meta_unchecked(const fx_id_table *table, size_t index,
                                                     size_t offset) {
    uint32_t value;
    FX_ID_COPY4(&value, (const uint8_t *)table->slots + index * table->stride + offset);
    return value;
}
static FX_ALWAYS_INLINE void fx_id_table_set_meta_unchecked(fx_id_table *table, size_t index, size_t offset,
                                                    uint32_t value) {
    FX_ID_COPY4((uint8_t *)table->slots + index * table->stride + offset, &value);
}
static FX_ALWAYS_INLINE int fx_id_table_contains_unchecked(const fx_id_table *table, uint64_t handle) {
    uint32_t index = (uint32_t)handle, generation = (uint32_t)(handle >> 32);
    if (!generation || index >= table->count)
        return 0;
    return fx_id_table_meta_unchecked(table, index, table->generation_offset) == generation &&
           fx_id_table_meta_unchecked(table, index, table->occupied_offset) != 0;
}
static FX_ALWAYS_INLINE int fx_id_table_add_unchecked(fx_id_table *table, uint64_t *handle) {
    size_t index;
    uint32_t generation;
    if (table->first_free != FX_ID_END) {
        uint32_t next;
        index = table->first_free;
        generation = fx_id_table_meta_unchecked(table, index, table->generation_offset);
        next = fx_id_table_meta_unchecked(table, index, table->next_offset);
        if (!generation || fx_id_table_meta_unchecked(table, index, table->occupied_offset) ||
            (next != FX_ID_END && (next >= table->count || next == index)))
            return FX_ID_INVALID_ARGUMENT;
        table->first_free = next;
    } else {
        if (table->count == table->capacity)
            return FX_ID_NO_SPACE;
        index = table->count;
        generation = 1;
        fx_id_table_set_meta_unchecked(table, index, table->generation_offset, 1);
        fx_id_table_set_meta_unchecked(table, index, table->next_offset, FX_ID_END);
        ++table->count;
    }
    fx_id_table_set_meta_unchecked(table, index, table->occupied_offset, 1);
    ++table->live;
    *handle = (uint64_t)generation << 32 | (uint32_t)index;
    return FX_ID_OK;
}
static FX_ALWAYS_INLINE int fx_id_table_remove_unchecked(fx_id_table *table, uint64_t handle) {
    uint32_t index = (uint32_t)handle, generation = (uint32_t)(handle >> 32);
    if (!fx_id_table_contains_unchecked(table, handle))
        return FX_ID_NOT_FOUND;
    fx_id_table_set_meta_unchecked(table, index, table->occupied_offset, 0);
    fx_id_table_set_meta_unchecked(table, index, table->generation_offset,
                                 generation == UINT32_MAX ? 1 : generation + 1);
    fx_id_table_set_meta_unchecked(table, index, table->next_offset, table->first_free);
    table->first_free = index;
    --table->live;
    return FX_ID_OK;
}
static FX_ALWAYS_INLINE int fx_id_table_next_unchecked(const fx_id_table *table, size_t *cursor,
                                               uint64_t *handle) {
    size_t at = *cursor;
    if (at > table->count)
        return FX_ID_INVALID_ARGUMENT;
    while (at < table->count) {
        size_t index = at++;
        if (fx_id_table_meta_unchecked(table, index, table->occupied_offset)) {
            *cursor = at;
            *handle = (uint64_t)fx_id_table_meta_unchecked(table, index, table->generation_offset)
                          << 32 |
                      (uint32_t)index;
            return FX_ID_OK;
        }
    }
    *cursor = at;
    return FX_ID_NOT_FOUND;
}
#ifdef __cplusplus
}
#endif
#endif
