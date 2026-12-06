// SPDX-License-Identifier: CC0-1.0
#ifndef FLUXION_ID_H
#define FLUXION_ID_H
#include <stdint.h>
#include <stddef.h>
#if defined(_WIN32) && defined(FX_ID_SHARED)
#ifdef FX_ID_BUILD
#define FX_ID_API __declspec(dllexport)
#else
#define FX_ID_API __declspec(dllimport)
#endif
#elif defined(FX_ID_SHARED) && defined(FX_ID_BUILD) && defined(__GNUC__)
#define FX_ID_API __attribute__((visibility("default")))
#else
#define FX_ID_API
#endif
#ifdef __cplusplus
extern "C" {
#endif
#define FXI_ABI_VERSION 1u
#define FXI_UUID_TEXT 36u
#define FXI_TYPEID_TEXT 90u
#define FXI_END UINT32_MAX
#define FXI_MAX_TIMESTAMP UINT64_C(0xFFFFFFFFFFFF)
typedef enum fxi_status {
    FXI_OK = 0,
    FXI_INVALID_ARGUMENT = 1,
    FXI_INVALID_CHARACTER = 2,
    FXI_INVALID_LENGTH = 3,
    FXI_NO_SPACE = 4,
    FXI_PREFIX_TOO_LONG = 5,
    FXI_INVALID_PREFIX = 6,
    FXI_INVALID_SUFFIX = 7,
    FXI_SUFFIX_OVERFLOW = 8,
    FXI_WRONG_PREFIX = 9,
    FXI_ENTROPY = 10,
    FXI_EXHAUSTED = 11,
    FXI_NOT_FOUND = 12
} fxi_status;
typedef struct fxi_uuid {
    uint8_t bytes[16];
} fxi_uuid;
typedef struct fxi_typeid {
    uint8_t prefix_bytes[63], prefix_len;
    fxi_uuid uuid;
} fxi_typeid;
typedef struct fxi_clock {
    int64_t last_ms;
    uint32_t counter, reserved;
} fxi_clock;
/* Fill every requested byte. Nonzero reports failure; output/state remain unchanged. */
typedef int (*fxi_random_fn)(void *context, uint8_t *out, size_t length);
typedef struct fxi_slot {
    uint32_t generation, next_free, occupied;
} fxi_slot;
/* Caller owns storage and values. Offsets describe three distinct u32 metadata fields.
   Storage may move between calls; reconstruct/update this view after growing it.
   Value construction/destruction belongs to the caller; the C core only manages handles. */
typedef struct fxi_table {
    void *slots;
    size_t capacity, count, stride, generation_offset, next_offset, occupied_offset, live;
    uint32_t first_free;
} fxi_table;
FX_ID_API uint32_t fxi_abi_version(void);
FX_ID_API size_t fxi_typeid_size(void);
FX_ID_API int fxi_uuid_parse(fxi_uuid *out, const uint8_t *text, size_t length);
/* style: 0 dashed, 1 compact, 2 urn. No trailing NUL is written. */
FX_ID_API int fxi_uuid_format(uint8_t *out, size_t capacity, const fxi_uuid *id, uint32_t upper,
                            uint32_t style, size_t *written);
FX_ID_API int fxi_uuid_random(fxi_uuid *out, fxi_random_fn random, void *context);
FX_ID_API int fxi_uuid_sortable(fxi_uuid *out, fxi_random_fn random, void *context, int64_t unix_ms);
FX_ID_API int fxi_uuid_counted(fxi_uuid *out, const uint8_t tail[8], int64_t unix_ms,
                             uint32_t counter);
FX_ID_API void fxi_clock_init(fxi_clock *clock);
FX_ID_API int fxi_clock_next(fxi_clock *clock, fxi_uuid *out, fxi_random_fn random, void *context,
                           int64_t unix_ms);
FX_ID_API int fxi_uuid_from_name(fxi_uuid *out, const fxi_uuid *namespace_id, const uint8_t *name,
                               size_t length);
FX_ID_API uint32_t fxi_uuid_version(const fxi_uuid *id);
/* ncs=0, RFC=1, Microsoft=2, reserved=3. Timestamp returns NOT_FOUND for non-v7. */
FX_ID_API uint32_t fxi_uuid_variant(const fxi_uuid *id);
FX_ID_API int fxi_uuid_timestamp(const fxi_uuid *id, int64_t *milliseconds);
FX_ID_API int fxi_uuid_compare(const fxi_uuid *a, const fxi_uuid *b);
FX_ID_API uint64_t fxi_uuid_hash(const fxi_uuid *id);
FX_ID_API int fxi_base32_encode(uint8_t *out, size_t capacity, const fxi_uuid *id);
FX_ID_API int fxi_base32_decode(fxi_uuid *out, const uint8_t *text, size_t length);
FX_ID_API int fxi_prefix_check(const uint8_t *prefix, size_t length);
FX_ID_API int fxi_typeid_init(fxi_typeid *out, const uint8_t *prefix, size_t length,
                            const fxi_uuid *uuid);
FX_ID_API int fxi_typeid_parse(fxi_typeid *out, const uint8_t *text, size_t length);
FX_ID_API int fxi_typeid_parse_kind(fxi_typeid *out, const uint8_t *text, size_t length,
                                  const uint8_t *prefix, size_t prefix_length);
FX_ID_API int fxi_typeid_format(uint8_t *out, size_t capacity, const fxi_typeid *id, size_t *written);
FX_ID_API int fxi_typeid_has_prefix(const fxi_typeid *id, const uint8_t *prefix, size_t length);
FX_ID_API int fxi_typeid_compare(const fxi_typeid *a, const fxi_typeid *b);
FX_ID_API uint64_t fxi_typeid_hash(const fxi_typeid *id);
FX_ID_API uint64_t fxi_handle_make(uint32_t index, uint32_t generation);
FX_ID_API uint32_t fxi_handle_index(uint64_t handle);
FX_ID_API uint32_t fxi_handle_generation(uint64_t handle);
FX_ID_API int fxi_handle_format(uint8_t *out, size_t capacity, uint64_t handle, size_t *written);
FX_ID_API void fxi_table_init(fxi_table *table, fxi_slot *slots, size_t capacity);
/* NO_SPACE asks the caller to grow storage. No mutation on error. */
FX_ID_API int fxi_table_add(fxi_table *table, uint64_t *handle);
FX_ID_API int fxi_table_contains(const fxi_table *table, uint64_t handle);
FX_ID_API int fxi_table_remove(fxi_table *table, uint64_t handle);
FX_ID_API int fxi_table_clear(fxi_table *table);
FX_ID_API int fxi_table_next(const fxi_table *table, size_t *cursor, uint64_t *handle);
#if defined(__GNUC__) || defined(__clang__)
#define FXI_COPY4(to, from) __builtin_memcpy((to), (from), 4)
#define FXI_INLINE inline __attribute__((always_inline))
#else
#include <string.h>
#define FXI_COPY4(to, from) memcpy((to), (from), 4)
#define FXI_INLINE inline
#endif
/* The table calls for a table known to be well formed - what a binding that
   keeps its own table so asks on every call, inline, without checking the
   table again each time. Each checked call is its unchecked one after that
   check, with the same results and the same errors otherwise. */
static FXI_INLINE uint32_t fxi_table_meta_unchecked(const fxi_table *table, size_t index,
                                                     size_t offset) {
    uint32_t value;
    FXI_COPY4(&value, (const uint8_t *)table->slots + index * table->stride + offset);
    return value;
}
static FXI_INLINE void fxi_table_set_meta_unchecked(fxi_table *table, size_t index, size_t offset,
                                                    uint32_t value) {
    FXI_COPY4((uint8_t *)table->slots + index * table->stride + offset, &value);
}
static FXI_INLINE int fxi_table_contains_unchecked(const fxi_table *table, uint64_t handle) {
    uint32_t index = (uint32_t)handle, generation = (uint32_t)(handle >> 32);
    if (!generation || index >= table->count)
        return 0;
    return fxi_table_meta_unchecked(table, index, table->generation_offset) == generation &&
           fxi_table_meta_unchecked(table, index, table->occupied_offset) != 0;
}
static FXI_INLINE int fxi_table_add_unchecked(fxi_table *table, uint64_t *handle) {
    size_t index;
    uint32_t generation;
    if (table->first_free != FXI_END) {
        uint32_t next;
        index = table->first_free;
        generation = fxi_table_meta_unchecked(table, index, table->generation_offset);
        next = fxi_table_meta_unchecked(table, index, table->next_offset);
        if (!generation || fxi_table_meta_unchecked(table, index, table->occupied_offset) ||
            (next != FXI_END && (next >= table->count || next == index)))
            return FXI_INVALID_ARGUMENT;
        table->first_free = next;
    } else {
        if (table->count == table->capacity)
            return FXI_NO_SPACE;
        index = table->count;
        generation = 1;
        fxi_table_set_meta_unchecked(table, index, table->generation_offset, 1);
        fxi_table_set_meta_unchecked(table, index, table->next_offset, FXI_END);
        ++table->count;
    }
    fxi_table_set_meta_unchecked(table, index, table->occupied_offset, 1);
    ++table->live;
    *handle = (uint64_t)generation << 32 | (uint32_t)index;
    return FXI_OK;
}
static FXI_INLINE int fxi_table_remove_unchecked(fxi_table *table, uint64_t handle) {
    uint32_t index = (uint32_t)handle, generation = (uint32_t)(handle >> 32);
    if (!fxi_table_contains_unchecked(table, handle))
        return FXI_NOT_FOUND;
    fxi_table_set_meta_unchecked(table, index, table->occupied_offset, 0);
    fxi_table_set_meta_unchecked(table, index, table->generation_offset,
                                 generation == UINT32_MAX ? 1 : generation + 1);
    fxi_table_set_meta_unchecked(table, index, table->next_offset, table->first_free);
    table->first_free = index;
    --table->live;
    return FXI_OK;
}
static FXI_INLINE int fxi_table_next_unchecked(const fxi_table *table, size_t *cursor,
                                               uint64_t *handle) {
    size_t at = *cursor;
    if (at > table->count)
        return FXI_INVALID_ARGUMENT;
    while (at < table->count) {
        size_t index = at++;
        if (fxi_table_meta_unchecked(table, index, table->occupied_offset)) {
            *cursor = at;
            *handle = (uint64_t)fxi_table_meta_unchecked(table, index, table->generation_offset)
                          << 32 |
                      (uint32_t)index;
            return FXI_OK;
        }
    }
    *cursor = at;
    return FXI_NOT_FOUND;
}
#ifdef __cplusplus
}
#endif
#endif
