// SPDX-License-Identifier: CC0-1.0
#include "fluxion_id.h"
#include <string.h>
#include <limits.h>

uint32_t fxi_abi_version(void) { return FXI_ABI_VERSION; }
size_t fxi_typeid_size(void) { return sizeof(fxi_typeid); }
static int valid(const void *p, size_t n) { return p || !n; }
static const char hex_lower[] = "0123456789abcdef", hex_upper[] = "0123456789ABCDEF";
static const char alphabet[] = "0123456789abcdefghjkmnpqrstvwxyz";
static int hex(uint8_t c) {
    if (c >= '0' && c <= '9')
        return c - '0';
    if (c >= 'a' && c <= 'f')
        return c - 'a' + 10;
    if (c >= 'A' && c <= 'F')
        return c - 'A' + 10;
    return -1;
}
static int compare(const uint8_t *a, size_t an, const uint8_t *b, size_t bn) {
    size_t n = an < bn ? an : bn;
    int order = n ? memcmp(a, b, n) : 0;
    return order ? ((order > 0) - (order < 0)) : ((an > bn) - (an < bn));
}
static void stamp(fxi_uuid *id, uint32_t version) {
    id->bytes[6] = (uint8_t)((id->bytes[6] & 15) | (version << 4));
    id->bytes[8] = (uint8_t)((id->bytes[8] & 63) | 128);
}
int fxi_uuid_parse(fxi_uuid *out, const uint8_t *text, size_t n) {
    if (!out || !valid(text, n))
        return FXI_INVALID_ARGUMENT;
    static const char urn[] = "urn:uuid:";
    size_t offset = 0;
    if (n >= 9) {
        int matches = 1;
        for (size_t i = 0; i < 9; ++i) {
            uint8_t c = text[i];
            if (c >= 'A' && c <= 'Z')
                c += 32;
            if (c != (uint8_t)urn[i])
                matches = 0;
        }
        if (matches) {
            offset = 9;
            n -= 9;
        }
    }
    const uint8_t *p = text ? text + offset : NULL;
    if (n >= 2 && p[0] == '{' && p[n - 1] == '}') {
        ++p;
        n -= 2;
    }
    fxi_uuid id = {{0}};
    size_t digits = 0;
    uint8_t high = 0;
    for (size_t i = 0; i < n; ++i) {
        if (p[i] == '-')
            continue;
        int value = hex(p[i]);
        if (value < 0)
            return FXI_INVALID_CHARACTER;
        if (digits >= 32)
            return FXI_INVALID_LENGTH;
        if (!(digits & 1))
            high = (uint8_t)value;
        else
            id.bytes[digits / 2] = (uint8_t)((high << 4) | value);
        ++digits;
    }
    if (digits != 32)
        return FXI_INVALID_LENGTH;
    *out = id;
    return 0;
}
int fxi_uuid_format(uint8_t *out, size_t cap, const fxi_uuid *id, uint32_t upper, uint32_t style,
                    size_t *written) {
    if (!id || !written || !valid(out, cap) || style > 2)
        return FXI_INVALID_ARGUMENT;
    size_t size = style == 1 ? 32 : style == 2 ? 45 : 36;
    if (cap < size)
        return FXI_NO_SPACE;
    uint8_t encoded[45];
    size_t at = 0;
    const char *digits = upper ? hex_upper : hex_lower;
    if (style == 2) {
        memcpy(encoded, "urn:uuid:", 9);
        at = 9;
    }
    for (size_t i = 0; i < 16; ++i) {
        if (style != 1 && (i == 4 || i == 6 || i == 8 || i == 10))
            encoded[at++] = '-';
        encoded[at++] = (uint8_t)digits[id->bytes[i] >> 4];
        encoded[at++] = (uint8_t)digits[id->bytes[i] & 15];
    }
    memcpy(out, encoded, at);
    *written = at;
    return 0;
}
int fxi_uuid_random(fxi_uuid *out, fxi_random_fn random, void *ctx) {
    if (!out || !random)
        return FXI_INVALID_ARGUMENT;
    fxi_uuid id;
    if (random(ctx, id.bytes, 16))
        return FXI_ENTROPY;
    stamp(&id, 4);
    *out = id;
    return 0;
}
static int64_t clamp_ms(int64_t ms) {
    return ms < 0 ? 0 : ((uint64_t)ms > FXI_MAX_TIMESTAMP ? (int64_t)FXI_MAX_TIMESTAMP : ms);
}
int fxi_uuid_counted(fxi_uuid *out, const uint8_t tail[8], int64_t ms, uint32_t counter) {
    if (!out || !tail || counter > 4095)
        return FXI_INVALID_ARGUMENT;
    fxi_uuid id;
    uint64_t value = (uint64_t)clamp_ms(ms);
    for (size_t i = 0; i < 6; ++i)
        id.bytes[5 - i] = (uint8_t)(value >> (i * 8));
    id.bytes[6] = (uint8_t)(counter >> 8);
    id.bytes[7] = (uint8_t)counter;
    memcpy(id.bytes + 8, tail, 8);
    stamp(&id, 7);
    *out = id;
    return 0;
}
int fxi_uuid_sortable(fxi_uuid *out, fxi_random_fn random, void *ctx, int64_t ms) {
    if (!out || !random)
        return FXI_INVALID_ARGUMENT;
    uint8_t counter[2], tail[8];
    if (random(ctx, counter, 2) || random(ctx, tail, 8))
        return FXI_ENTROPY;
    return fxi_uuid_counted(out, tail, ms,
                            ((uint32_t)counter[0] | (uint32_t)counter[1] << 8) & 4095);
}
void fxi_clock_init(fxi_clock *clock) {
    if (clock) {
        clock->last_ms = INT64_MIN;
        clock->counter = 0;
        clock->reserved = 0;
    }
}
int fxi_clock_next(fxi_clock *clock, fxi_uuid *out, fxi_random_fn random, void *ctx, int64_t ms) {
    if (!clock || !out || !random || clock->counter > 4095)
        return FXI_INVALID_ARGUMENT;
    fxi_clock next = *clock;
    ms = clamp_ms(ms);
    if (ms > next.last_ms) {
        uint8_t seed[2];
        if (random(ctx, seed, 2))
            return FXI_ENTROPY;
        next.last_ms = ms;
        next.counter = ((uint32_t)seed[0] | (uint32_t)seed[1] << 8) & 2047;
    } else if (next.counter == 4095) {
        if ((uint64_t)next.last_ms >= FXI_MAX_TIMESTAMP)
            return FXI_EXHAUSTED;
        ++next.last_ms;
        next.counter = 0;
    } else
        ++next.counter;
    uint8_t tail[8];
    if (random(ctx, tail, 8))
        return FXI_ENTROPY;
    fxi_uuid id;
    int status = fxi_uuid_counted(&id, tail, next.last_ms, next.counter);
    if (status)
        return status;
    *out = id;
    *clock = next;
    return 0;
}
/* SHA-1 is used only for the UUIDv5 byte format. */
typedef struct sha1 {
    uint32_t h[5];
    uint64_t length;
    uint8_t block[64];
    size_t used;
} sha1;
static uint32_t rotl(uint32_t x, uint32_t n) { return (x << n) | (x >> (32 - n)); }
static uint32_t be32(const uint8_t *p) {
    return (uint32_t)p[0] << 24 | (uint32_t)p[1] << 16 | (uint32_t)p[2] << 8 | p[3];
}
static void sha_block(sha1 *s) {
    uint32_t w[80];
    for (size_t i = 0; i < 16; ++i)
        w[i] = be32(s->block + i * 4);
    for (size_t i = 16; i < 80; ++i)
        w[i] = rotl(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1);
    uint32_t a = s->h[0], b = s->h[1], c = s->h[2], d = s->h[3], e = s->h[4];
    for (size_t i = 0; i < 80; ++i) {
        uint32_t f, k;
        if (i < 20) {
            f = (b & c) | (~b & d);
            k = 0x5A827999;
        } else if (i < 40) {
            f = b ^ c ^ d;
            k = 0x6ED9EBA1;
        } else if (i < 60) {
            f = (b & c) | (b & d) | (c & d);
            k = 0x8F1BBCDC;
        } else {
            f = b ^ c ^ d;
            k = 0xCA62C1D6;
        }
        uint32_t t = rotl(a, 5) + f + e + k + w[i];
        e = d;
        d = c;
        c = rotl(b, 30);
        b = a;
        a = t;
    }
    s->h[0] += a;
    s->h[1] += b;
    s->h[2] += c;
    s->h[3] += d;
    s->h[4] += e;
}
static void sha_update(sha1 *s, const uint8_t *p, size_t n) {
    s->length += (uint64_t)n;
    while (n) {
        size_t take = 64 - s->used;
        if (take > n)
            take = n;
        memcpy(s->block + s->used, p, take);
        s->used += take;
        p += take;
        n -= take;
        if (s->used == 64) {
            sha_block(s);
            s->used = 0;
        }
    }
}
int fxi_uuid_from_name(fxi_uuid *out, const fxi_uuid *ns, const uint8_t *name, size_t n) {
    if (!out || !ns || !valid(name, n))
        return FXI_INVALID_ARGUMENT;
    if ((uint64_t)n > UINT64_MAX / 8 - 16)
        return FXI_INVALID_LENGTH;
    sha1 s = {{0x67452301, 0xEFCDAB89, 0x98BADCFE, 0x10325476, 0xC3D2E1F0}, 0, {0}, 0};
    sha_update(&s, ns->bytes, 16);
    sha_update(&s, name, n);
    uint64_t bits = s.length * 8;
    const uint8_t marker = 128, zero = 0;
    sha_update(&s, &marker, 1);
    while (s.used != 56)
        sha_update(&s, &zero, 1);
    uint8_t length[8];
    for (size_t i = 0; i < 8; ++i)
        length[7 - i] = (uint8_t)(bits >> (8 * i));
    sha_update(&s, length, 8);
    fxi_uuid id;
    for (size_t i = 0; i < 16; ++i)
        id.bytes[i] = (uint8_t)(s.h[i / 4] >> (24 - 8 * (i % 4)));
    stamp(&id, 5);
    *out = id;
    return 0;
}
uint32_t fxi_uuid_version(const fxi_uuid *id) { return id ? id->bytes[6] >> 4 : 0; }
uint32_t fxi_uuid_variant(const fxi_uuid *id) {
    if (!id)
        return 0;
    uint8_t b = id->bytes[8];
    return !(b & 128) ? 0 : (b & 192) == 128 ? 1 : (b & 224) == 192 ? 2 : 3;
}
int fxi_uuid_timestamp(const fxi_uuid *id, int64_t *ms) {
    if (!id || !ms)
        return FXI_INVALID_ARGUMENT;
    if (fxi_uuid_version(id) != 7)
        return FXI_NOT_FOUND;
    uint64_t value = 0;
    for (size_t i = 0; i < 6; ++i)
        value = (value << 8) | id->bytes[i];
    *ms = (int64_t)value;
    return 0;
}
int fxi_uuid_compare(const fxi_uuid *a, const fxi_uuid *b) {
    return a && b ? compare(a->bytes, 16, b->bytes, 16) : 0;
}
/* Wyhash's public-domain mixing scheme, kept byte-compatible with the original Zig API. */
static uint64_t read_le(const uint8_t *p, size_t n) {
    uint64_t v = 0;
    for (size_t i = 0; i < n; ++i)
        v |= (uint64_t)p[i] << (8 * i);
    return v;
}
static void product(uint64_t a, uint64_t b, uint64_t *low, uint64_t *high) {
    uint64_t al = (uint32_t)a, ah = a >> 32, bl = (uint32_t)b, bh = b >> 32;
    uint64_t ll = al * bl, lh = al * bh, hl = ah * bl, hh = ah * bh,
             middle = (ll >> 32) + (uint32_t)lh + (uint32_t)hl;
    *low = (middle << 32) | (uint32_t)ll;
    *high = hh + (lh >> 32) + (hl >> 32) + (middle >> 32);
}
static uint64_t mix(uint64_t a, uint64_t b) {
    uint64_t lo, hi;
    product(a, b, &lo, &hi);
    return lo ^ hi;
}
static uint64_t hash_bytes(const uint8_t *p, size_t n) {
    const uint64_t secret[4] = {UINT64_C(0xa0761d6478bd642f), UINT64_C(0xe7037ed1a0b428db),
                                UINT64_C(0x8ebc6af09c88c6e3), UINT64_C(0x589965cc75374cc3)};
    uint64_t state[3];
    state[0] = mix(secret[0], secret[1]);
    state[1] = state[2] = state[0];
    uint64_t a, b;
    if (n <= 16) {
        if (n >= 4) {
            size_t quarter = (n >> 3) << 2;
            a = (read_le(p, 4) << 32) | read_le(p + quarter, 4);
            b = (read_le(p + n - 4, 4) << 32) | read_le(p + n - 4 - quarter, 4);
        } else if (n) {
            a = (uint64_t)p[0] << 16 | (uint64_t)p[n / 2] << 8 | p[n - 1];
            b = 0;
        } else
            a = b = 0;
    } else {
        size_t i = 0;
        if (n >= 48) {
            while (i + 48 < n) {
                for (size_t j = 0; j < 3; ++j)
                    state[j] = mix(read_le(p + i + 16 * j, 8) ^ secret[j + 1],
                                   read_le(p + i + 16 * j + 8, 8) ^ state[j]);
                i += 48;
            }
            state[0] ^= state[1] ^ state[2];
        }
        while (i + 16 < n) {
            state[0] = mix(read_le(p + i, 8) ^ secret[1], read_le(p + i + 8, 8) ^ state[0]);
            i += 16;
        }
        a = read_le(p + n - 16, 8);
        b = read_le(p + n - 8, 8);
    }
    a ^= secret[1];
    b ^= state[0];
    uint64_t lo, hi;
    product(a, b, &lo, &hi);
    return mix(lo ^ secret[0] ^ (uint64_t)n, hi ^ secret[1]);
}
uint64_t fxi_uuid_hash(const fxi_uuid *id) { return id ? hash_bytes(id->bytes, 16) : 0; }
int fxi_base32_encode(uint8_t *out, size_t cap, const fxi_uuid *id) {
    if (!id || !valid(out, cap))
        return FXI_INVALID_ARGUMENT;
    if (cap < 26)
        return FXI_NO_SPACE;
    uint8_t encoded[26];
    for (size_t i = 0; i < 26; ++i) {
        uint32_t digit = 0;
        for (size_t j = 0; j < 5; ++j) {
            size_t bit = i * 5 + j;
            digit <<= 1;
            if (bit >= 2) {
                bit -= 2;
                digit |= (id->bytes[bit / 8] >> (7 - bit % 8)) & 1;
            }
        }
        encoded[i] = (uint8_t)alphabet[digit];
    }
    memcpy(out, encoded, 26);
    return 0;
}
static int digit32(uint8_t c) {
    const char *found = memchr(alphabet, c, 32);
    return found ? (int)(found - alphabet) : -1;
}
int fxi_base32_decode(fxi_uuid *out, const uint8_t *text, size_t n) {
    if (!out || !valid(text, n))
        return FXI_INVALID_ARGUMENT;
    if (n != 26)
        return FXI_INVALID_LENGTH;
    int first = digit32(text[0]);
    if (first < 0)
        return FXI_INVALID_CHARACTER;
    if (first > 7)
        return FXI_SUFFIX_OVERFLOW;
    fxi_uuid id = {{0}};
    for (size_t i = 0; i < 26; ++i) {
        int d = digit32(text[i]);
        if (d < 0)
            return FXI_INVALID_CHARACTER;
        for (size_t j = 0; j < 5; ++j) {
            size_t bit = i * 5 + j;
            if (bit >= 2) {
                bit -= 2;
                id.bytes[bit / 8] |= (uint8_t)(((d >> (4 - j)) & 1) << (7 - bit % 8));
            }
        }
    }
    *out = id;
    return 0;
}
int fxi_prefix_check(const uint8_t *p, size_t n) {
    if (!valid(p, n))
        return FXI_INVALID_ARGUMENT;
    if (n > 63)
        return FXI_PREFIX_TOO_LONG;
    if (!n)
        return 0;
    if (p[0] == '_' || p[n - 1] == '_')
        return FXI_INVALID_PREFIX;
    for (size_t i = 0; i < n; ++i)
        if (!(p[i] >= 'a' && p[i] <= 'z') && p[i] != '_')
            return FXI_INVALID_PREFIX;
    return 0;
}
int fxi_typeid_init(fxi_typeid *out, const uint8_t *prefix, size_t n, const fxi_uuid *uuid) {
    if (!out || !uuid)
        return FXI_INVALID_ARGUMENT;
    int rc = fxi_prefix_check(prefix, n);
    if (rc)
        return rc;
    fxi_typeid id = {{0}, 0, {{0}}};
    if (n)
        memcpy(id.prefix_bytes, prefix, n);
    id.prefix_len = (uint8_t)n;
    id.uuid = *uuid;
    *out = id;
    return 0;
}
int fxi_typeid_parse(fxi_typeid *out, const uint8_t *text, size_t n) {
    if (!out || !valid(text, n))
        return FXI_INVALID_ARGUMENT;
    size_t cut = SIZE_MAX;
    for (size_t i = 0; i < n; ++i)
        if (text[i] == '_')
            cut = i;
    size_t prefix_len = cut == SIZE_MAX ? 0 : cut;
    if (cut == 0)
        return FXI_INVALID_PREFIX;
    int rc = fxi_prefix_check(text, prefix_len);
    if (rc)
        return rc;
    size_t offset = cut == SIZE_MAX ? 0 : cut + 1;
    if (n - offset != 26)
        return FXI_INVALID_SUFFIX;
    fxi_uuid uuid;
    rc = fxi_base32_decode(&uuid, text + offset, 26);
    if (rc)
        return rc == FXI_SUFFIX_OVERFLOW ? rc : FXI_INVALID_SUFFIX;
    return fxi_typeid_init(out, text, prefix_len, &uuid);
}
static int type_valid(const fxi_typeid *id) {
    return id && id->prefix_len <= 63 && !fxi_prefix_check(id->prefix_bytes, id->prefix_len);
}
int fxi_typeid_has_prefix(const fxi_typeid *id, const uint8_t *p, size_t n) {
    return type_valid(id) && valid(p, n) && n == id->prefix_len &&
           (!n || !memcmp(id->prefix_bytes, p, n));
}
int fxi_typeid_parse_kind(fxi_typeid *out, const uint8_t *text, size_t n, const uint8_t *prefix,
                          size_t pn) {
    if (!out || !valid(prefix, pn))
        return FXI_INVALID_ARGUMENT;
    int prefix_status = fxi_prefix_check(prefix, pn);
    if (prefix_status)
        return prefix_status;
    fxi_typeid id;
    int rc = fxi_typeid_parse(&id, text, n);
    if (rc)
        return rc;
    if (!fxi_typeid_has_prefix(&id, prefix, pn))
        return FXI_WRONG_PREFIX;
    *out = id;
    return 0;
}
int fxi_typeid_format(uint8_t *out, size_t cap, const fxi_typeid *id, size_t *written) {
    if (!written || !valid(out, cap) || !type_valid(id))
        return FXI_INVALID_ARGUMENT;
    size_t n = id->prefix_len ? 1 + id->prefix_len : 0;
    if (cap < n + 26)
        return FXI_NO_SPACE;
    uint8_t text[90];
    if (id->prefix_len) {
        memcpy(text, id->prefix_bytes, id->prefix_len);
        text[id->prefix_len] = '_';
    }
    int rc = fxi_base32_encode(text + n, 26, &id->uuid);
    if (rc)
        return rc;
    memcpy(out, text, n + 26);
    *written = n + 26;
    return 0;
}
int fxi_typeid_compare(const fxi_typeid *a, const fxi_typeid *b) {
    if (!type_valid(a) || !type_valid(b))
        return 0;
    int order = compare(a->prefix_bytes, a->prefix_len, b->prefix_bytes, b->prefix_len);
    return order ? order : fxi_uuid_compare(&a->uuid, &b->uuid);
}
uint64_t fxi_typeid_hash(const fxi_typeid *id) {
    if (!type_valid(id))
        return 0;
    uint8_t bytes[79];
    memcpy(bytes, id->prefix_bytes, id->prefix_len);
    memcpy(bytes + id->prefix_len, id->uuid.bytes, 16);
    return hash_bytes(bytes, id->prefix_len + 16);
}
uint64_t fxi_handle_make(uint32_t index, uint32_t generation) {
    return (uint64_t)generation << 32 | index;
}
uint32_t fxi_handle_index(uint64_t h) { return (uint32_t)h; }
uint32_t fxi_handle_generation(uint64_t h) { return (uint32_t)(h >> 32); }
static size_t decimal(uint8_t *p, uint32_t value) {
    uint8_t temp[10];
    size_t n = 0;
    do {
        temp[n++] = (uint8_t)('0' + value % 10);
        value /= 10;
    } while (value);
    for (size_t i = 0; i < n; ++i)
        p[i] = temp[n - 1 - i];
    return n;
}
int fxi_handle_format(uint8_t *out, size_t cap, uint64_t h, size_t *written) {
    if (!written || !valid(out, cap))
        return FXI_INVALID_ARGUMENT;
    uint8_t temp[22];
    size_t n;
    if (!fxi_handle_generation(h)) {
        memcpy(temp, "#none", 5);
        n = 5;
    } else {
        temp[0] = '#';
        n = 1 + decimal(temp + 1, fxi_handle_index(h));
        temp[n++] = 'v';
        n += decimal(temp + n, fxi_handle_generation(h));
    }
    if (cap < n)
        return FXI_NO_SPACE;
    memcpy(out, temp, n);
    *written = n;
    return 0;
}

static int table_valid(const fxi_table *t) {
    if (!t || t->capacity > UINT32_MAX || t->count > t->capacity || t->live > t->count ||
        !valid(t->slots, t->capacity) || t->stride < 4 || t->capacity > SIZE_MAX / t->stride)
        return 0;
    size_t a = t->generation_offset, b = t->next_offset, c = t->occupied_offset;
    if (a > t->stride - 4 || b > t->stride - 4 || c > t->stride - 4)
        return 0;
    if ((a < b ? b - a : a - b) < 4 || (a < c ? c - a : a - c) < 4 || (b < c ? c - b : b - c) < 4)
        return 0;
    return t->first_free == FXI_END || t->first_free < t->count;
}
static uint32_t meta(const fxi_table *t, size_t index, size_t offset) {
    uint32_t value;
    memcpy(&value, (const uint8_t *)t->slots + index * t->stride + offset, 4);
    return value;
}
static void set_meta(fxi_table *t, size_t index, size_t offset, uint32_t value) {
    memcpy((uint8_t *)t->slots + index * t->stride + offset, &value, 4);
}
void fxi_table_init(fxi_table *t, fxi_slot *slots, size_t capacity) {
    if (!t)
        return;
    memset(t, 0, sizeof(*t));
    t->slots = slots;
    t->capacity = capacity;
    t->stride = sizeof(fxi_slot);
    t->generation_offset = offsetof(fxi_slot, generation);
    t->next_offset = offsetof(fxi_slot, next_free);
    t->occupied_offset = offsetof(fxi_slot, occupied);
    t->first_free = FXI_END;
}
int fxi_table_add(fxi_table *t, uint64_t *handle) {
    if (!handle || !table_valid(t))
        return FXI_INVALID_ARGUMENT;
    size_t index;
    uint32_t gen;
    if (t->first_free != FXI_END) {
        index = t->first_free;
        gen = meta(t, index, t->generation_offset);
        uint32_t next = meta(t, index, t->next_offset);
        if (!gen || meta(t, index, t->occupied_offset) ||
            (next != FXI_END && (next >= t->count || next == index)))
            return FXI_INVALID_ARGUMENT;
        t->first_free = next;
    } else {
        if (t->count == t->capacity)
            return FXI_NO_SPACE;
        index = t->count;
        gen = 1;
        set_meta(t, index, t->generation_offset, 1);
        set_meta(t, index, t->next_offset, FXI_END);
        ++t->count;
    }
    set_meta(t, index, t->occupied_offset, 1);
    ++t->live;
    *handle = fxi_handle_make((uint32_t)index, gen);
    return 0;
}
int fxi_table_contains(const fxi_table *t, uint64_t handle) {
    if (!table_valid(t))
        return 0;
    uint32_t index = fxi_handle_index(handle), gen = fxi_handle_generation(handle);
    return gen && index < t->count && meta(t, index, t->generation_offset) == gen &&
           meta(t, index, t->occupied_offset) != 0;
}
static uint32_t next_generation(uint32_t gen) { return gen == UINT32_MAX ? 1 : gen + 1; }
int fxi_table_remove(fxi_table *t, uint64_t handle) {
    if (!table_valid(t))
        return FXI_INVALID_ARGUMENT;
    if (!fxi_table_contains(t, handle))
        return FXI_NOT_FOUND;
    size_t index = fxi_handle_index(handle);
    set_meta(t, index, t->occupied_offset, 0);
    set_meta(t, index, t->generation_offset, next_generation(fxi_handle_generation(handle)));
    set_meta(t, index, t->next_offset, t->first_free);
    t->first_free = (uint32_t)index;
    --t->live;
    return 0;
}
int fxi_table_clear(fxi_table *t) {
    if (!table_valid(t))
        return FXI_INVALID_ARGUMENT;
    t->first_free = FXI_END;
    for (size_t i = t->count; i > 0; --i) {
        size_t index = i - 1;
        if (meta(t, index, t->occupied_offset)) {
            set_meta(t, index, t->generation_offset,
                     next_generation(meta(t, index, t->generation_offset)));
            set_meta(t, index, t->occupied_offset, 0);
        }
        set_meta(t, index, t->next_offset, t->first_free);
        t->first_free = (uint32_t)index;
    }
    t->live = 0;
    return 0;
}
int fxi_table_next(const fxi_table *t, size_t *cursor, uint64_t *handle) {
    if (!cursor || !handle || !table_valid(t) || *cursor > t->count)
        return FXI_INVALID_ARGUMENT;
    while (*cursor < t->count) {
        size_t i = (*cursor)++;
        if (meta(t, i, t->occupied_offset)) {
            *handle = fxi_handle_make((uint32_t)i, meta(t, i, t->generation_offset));
            return 0;
        }
    }
    return FXI_NOT_FOUND;
}
