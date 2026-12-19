// SPDX-License-Identifier: MIT OR Apache-2.0
#include "fluxion_id.h"
#include <string.h>
#include <limits.h>

uint32_t fx_id_abi_version(void) { return FX_ID_ABI_VERSION; }
size_t fx_id_typeid_size(void) { return sizeof(fx_id_typeid); }
static int valid(const void *p, size_t n) { return p || !n; }
static uint32_t be32(const uint8_t *p) {
    return (uint32_t)p[0] << 24 | (uint32_t)p[1] << 16 | (uint32_t)p[2] << 8 | p[3];
}
static const char alphabet[] = "0123456789abcdefghjkmnpqrstvwxyz";
/* Each digit's value plus one; zero is no digit. */
static const uint8_t hex_values[256] = {
    ['0'] = 1,  ['1'] = 2,  ['2'] = 3,  ['3'] = 4,  ['4'] = 5,  ['5'] = 6,  ['6'] = 7,
    ['7'] = 8,  ['8'] = 9,  ['9'] = 10, ['a'] = 11, ['b'] = 12, ['c'] = 13, ['d'] = 14,
    ['e'] = 15, ['f'] = 16, ['A'] = 11, ['B'] = 12, ['C'] = 13, ['D'] = 14, ['E'] = 15,
    ['F'] = 16,
};
static const uint8_t base32_values[256] = {
    ['0'] = 1,  ['1'] = 2,  ['2'] = 3,  ['3'] = 4,  ['4'] = 5,  ['5'] = 6,  ['6'] = 7,
    ['7'] = 8,  ['8'] = 9,  ['9'] = 10, ['a'] = 11, ['b'] = 12, ['c'] = 13, ['d'] = 14,
    ['e'] = 15, ['f'] = 16, ['g'] = 17, ['h'] = 18, ['j'] = 19, ['k'] = 20, ['m'] = 21,
    ['n'] = 22, ['p'] = 23, ['q'] = 24, ['r'] = 25, ['s'] = 26, ['t'] = 27, ['v'] = 28,
    ['w'] = 29, ['x'] = 30, ['y'] = 31, ['z'] = 32,
};
static int hex(uint8_t c) { return (int)hex_values[c] - 1; }
static int compare(const uint8_t *a, size_t an, const uint8_t *b, size_t bn) {
    size_t n = an < bn ? an : bn;
    int order = n ? memcmp(a, b, n) : 0;
    return order ? ((order > 0) - (order < 0)) : ((an > bn) - (an < bn));
}
static void stamp(fx_id_uuid *id, uint32_t version) {
    id->bytes[6] = (uint8_t)((id->bytes[6] & 15) | (version << 4));
    id->bytes[8] = (uint8_t)((id->bytes[8] & 63) | 128);
}
/* The canonical 8-4-4-4-12 form, the one almost every caller has; zero when
   the text is anything else, which the general path then reads. */
static const uint8_t dashed_at[16] = {0, 2, 4, 6, 9, 11, 14, 16, 19, 21, 24, 26, 28, 30, 32, 34};
static int parse_canonical(fx_id_uuid *out, const uint8_t *text) {
    const uint8_t *at = dashed_at;
    if (text[8] != '-' || text[13] != '-' || text[18] != '-' || text[23] != '-')
        return 0;
    unsigned bad = 0;
    fx_id_uuid id;
    for (size_t i = 0; i < 16; ++i) {
        unsigned high = hex_values[text[at[i]]], low = hex_values[text[at[i] + 1]];
        bad |= (high - 1) | (low - 1);
        id.bytes[i] = (uint8_t)((high - 1) << 4 | (low - 1));
    }
    if (bad & ~15u)
        return 0;
    *out = id;
    return 1;
}
int fx_id_uuid_parse(fx_id_uuid *out, const uint8_t *text, size_t n) {
    if (!out || !valid(text, n))
        return FX_ID_INVALID_ARGUMENT;
    if (n == 36 && parse_canonical(out, text))
        return 0;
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
    fx_id_uuid id = {{0}};
    size_t digits = 0;
    uint8_t high = 0;
    for (size_t i = 0; i < n; ++i) {
        if (p[i] == '-')
            continue;
        int value = hex(p[i]);
        if (value < 0)
            return FX_ID_INVALID_CHARACTER;
        if (digits >= 32)
            return FX_ID_INVALID_LENGTH;
        if (!(digits & 1))
            high = (uint8_t)value;
        else
            id.bytes[digits / 2] = (uint8_t)((high << 4) | value);
        ++digits;
    }
    if (digits != 32)
        return FX_ID_INVALID_LENGTH;
    *out = id;
    return 0;
}
int fx_id_uuid_format(uint8_t *out, size_t cap, const fx_id_uuid *id, uint32_t upper, uint32_t style,
                    size_t *written) {
    if (!id || !written || !valid(out, cap) || style > 2)
        return FX_ID_INVALID_ARGUMENT;
    size_t size = style == 1 ? 32 : style == 2 ? 45 : 36;
    if (cap < size)
        return FX_ID_NO_SPACE;
    /* Eight bytes to sixteen digits at once: each nibble spread to a byte,
       then '0' added, and the distance to 'a' or 'A' for the ones past 9. */
    uint8_t compact[32];
    uint64_t letter = upper ? 0x07 : 0x27;
    for (size_t half = 0; half < 2; ++half) {
        for (size_t quarter = 0; quarter < 2; ++quarter) {
            uint64_t x = be32(id->bytes + 8 * half + 4 * quarter);
            x = (x | x << 16) & UINT64_C(0x0000FFFF0000FFFF);
            x = (x | x << 8) & UINT64_C(0x00FF00FF00FF00FF);
            x = (x | x << 4) & UINT64_C(0x0F0F0F0F0F0F0F0F);
            uint64_t past9 = ((x + UINT64_C(0x0606060606060606)) >> 4) & UINT64_C(0x0101010101010101);
            x += UINT64_C(0x3030303030303030) + past9 * letter;
            for (size_t i = 0; i < 8; ++i)
                compact[16 * half + 8 * quarter + i] = (uint8_t)(x >> (56 - 8 * i));
        }
    }
    uint8_t *o = out;
    if (style == 2) {
        memcpy(o, "urn:uuid:", 9);
        o += 9;
    }
    if (style == 1)
        memcpy(o, compact, 32);
    else {
        memcpy(o, compact, 8);
        o[8] = '-';
        memcpy(o + 9, compact + 8, 4);
        o[13] = '-';
        memcpy(o + 14, compact + 12, 4);
        o[18] = '-';
        memcpy(o + 19, compact + 16, 4);
        o[23] = '-';
        memcpy(o + 24, compact + 20, 12);
    }
    *written = size;
    return 0;
}
int fx_id_uuid_random(fx_id_uuid *out, fx_id_random_fn random, void *ctx) {
    if (!out || !random)
        return FX_ID_INVALID_ARGUMENT;
    fx_id_uuid id;
    if (random(ctx, id.bytes, 16))
        return FX_ID_ENTROPY;
    stamp(&id, 4);
    *out = id;
    return 0;
}
static int64_t clamp_ms(int64_t ms) {
    return ms < 0 ? 0 : ((uint64_t)ms > FX_ID_MAX_TIMESTAMP ? (int64_t)FX_ID_MAX_TIMESTAMP : ms);
}
int fx_id_uuid_counted(fx_id_uuid *out, const uint8_t tail[8], int64_t ms, uint32_t counter) {
    if (!out || !tail || counter > 4095)
        return FX_ID_INVALID_ARGUMENT;
    fx_id_uuid id;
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
int fx_id_uuid_sortable(fx_id_uuid *out, fx_id_random_fn random, void *ctx, int64_t ms) {
    if (!out || !random)
        return FX_ID_INVALID_ARGUMENT;
    uint8_t counter[2], tail[8];
    if (random(ctx, counter, 2) || random(ctx, tail, 8))
        return FX_ID_ENTROPY;
    return fx_id_uuid_counted(out, tail, ms,
                            ((uint32_t)counter[0] | (uint32_t)counter[1] << 8) & 4095);
}
void fx_id_clock_init(fx_id_clock *clock) {
    if (clock) {
        clock->last_ms = INT64_MIN;
        clock->counter = 0;
        clock->reserved = 0;
    }
}
int fx_id_clock_next(fx_id_clock *clock, fx_id_uuid *out, fx_id_random_fn random, void *ctx, int64_t ms) {
    if (!clock || !out || !random || clock->counter > 4095)
        return FX_ID_INVALID_ARGUMENT;
    fx_id_clock next = *clock;
    ms = clamp_ms(ms);
    if (ms > next.last_ms) {
        uint8_t seed[2];
        if (random(ctx, seed, 2))
            return FX_ID_ENTROPY;
        next.last_ms = ms;
        next.counter = ((uint32_t)seed[0] | (uint32_t)seed[1] << 8) & 2047;
    } else if (next.counter == 4095) {
        if ((uint64_t)next.last_ms >= FX_ID_MAX_TIMESTAMP)
            return FX_ID_EXHAUSTED;
        ++next.last_ms;
        next.counter = 0;
    } else
        ++next.counter;
    uint8_t tail[8];
    if (random(ctx, tail, 8))
        return FX_ID_ENTROPY;
    fx_id_uuid id;
    int status = fx_id_uuid_counted(&id, tail, next.last_ms, next.counter);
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
#define SHA_ROUND(f, k, i)                                                                         \
    do {                                                                                           \
        uint32_t t = rotl(a, 5) + (f) + e + (k) + w[i];                                            \
        e = d;                                                                                     \
        d = c;                                                                                     \
        c = rotl(b, 30);                                                                           \
        b = a;                                                                                     \
        a = t;                                                                                     \
    } while (0)
static void sha_block(uint32_t h[5], const uint8_t *block) {
    uint32_t w[80];
    for (size_t i = 0; i < 16; ++i)
        w[i] = be32(block + i * 4);
    for (size_t i = 16; i < 80; ++i)
        w[i] = rotl(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1);
    uint32_t a = h[0], b = h[1], c = h[2], d = h[3], e = h[4];
    for (size_t i = 0; i < 20; ++i)
        SHA_ROUND((b & c) | (~b & d), 0x5A827999u, i);
    for (size_t i = 20; i < 40; ++i)
        SHA_ROUND(b ^ c ^ d, 0x6ED9EBA1u, i);
    for (size_t i = 40; i < 60; ++i)
        SHA_ROUND((b & c) | (b & d) | (c & d), 0x8F1BBCDCu, i);
    for (size_t i = 60; i < 80; ++i)
        SHA_ROUND(b ^ c ^ d, 0xCA62C1D6u, i);
    h[0] += a;
    h[1] += b;
    h[2] += c;
    h[3] += d;
    h[4] += e;
}
#undef SHA_ROUND
static void sha_update(sha1 *s, const uint8_t *p, size_t n) {
    s->length += (uint64_t)n;
    if (s->used) {
        size_t take = 64 - s->used;
        if (take > n)
            take = n;
        memcpy(s->block + s->used, p, take);
        s->used += take;
        p += take;
        n -= take;
        if (s->used < 64)
            return;
        sha_block(s->h, s->block);
        s->used = 0;
    }
    for (; n >= 64; p += 64, n -= 64)
        sha_block(s->h, p);
    if (n)
        memcpy(s->block, p, n);
    s->used = n;
}
int fx_id_uuid_from_name(fx_id_uuid *out, const fx_id_uuid *ns, const uint8_t *name, size_t n) {
    if (!out || !ns || !valid(name, n))
        return FX_ID_INVALID_ARGUMENT;
    if ((uint64_t)n > UINT64_MAX / 8 - 16)
        return FX_ID_INVALID_LENGTH;
    sha1 s = {{0x67452301, 0xEFCDAB89, 0x98BADCFE, 0x10325476, 0xC3D2E1F0}, 0, {0}, 0};
    sha_update(&s, ns->bytes, 16);
    if (n)
        sha_update(&s, name, n);
    uint64_t bits = s.length * 8;
    s.block[s.used++] = 128;
    if (s.used > 56) {
        memset(s.block + s.used, 0, 64 - s.used);
        sha_block(s.h, s.block);
        s.used = 0;
    }
    memset(s.block + s.used, 0, 56 - s.used);
    for (size_t i = 0; i < 8; ++i)
        s.block[63 - i] = (uint8_t)(bits >> (8 * i));
    sha_block(s.h, s.block);
    fx_id_uuid id;
    for (size_t i = 0; i < 16; ++i)
        id.bytes[i] = (uint8_t)(s.h[i / 4] >> (24 - 8 * (i % 4)));
    stamp(&id, 5);
    *out = id;
    return 0;
}
uint32_t fx_id_uuid_version(const fx_id_uuid *id) { return id ? id->bytes[6] >> 4 : 0; }
uint32_t fx_id_uuid_variant(const fx_id_uuid *id) {
    if (!id)
        return 0;
    uint8_t b = id->bytes[8];
    return !(b & 128) ? 0 : (b & 192) == 128 ? 1 : (b & 224) == 192 ? 2 : 3;
}
int fx_id_uuid_timestamp(const fx_id_uuid *id, int64_t *ms) {
    if (!id || !ms)
        return FX_ID_INVALID_ARGUMENT;
    if (fx_id_uuid_version(id) != 7)
        return FX_ID_NOT_FOUND;
    uint64_t value = 0;
    for (size_t i = 0; i < 6; ++i)
        value = (value << 8) | id->bytes[i];
    *ms = (int64_t)value;
    return 0;
}
int fx_id_uuid_compare(const fx_id_uuid *a, const fx_id_uuid *b) {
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
uint64_t fx_id_uuid_hash(const fx_id_uuid *id) { return id ? hash_bytes(id->bytes, 16) : 0; }
/* The 26 digits are the uuid's 128 bits behind two zero bits, five bits a
   digit from the top: two 64-bit halves, shifted. */
static uint64_t be64(const uint8_t *p) { return (uint64_t)be32(p) << 32 | be32(p + 4); }
int fx_id_base32_encode(uint8_t *out, size_t cap, const fx_id_uuid *id) {
    if (!id || !valid(out, cap))
        return FX_ID_INVALID_ARGUMENT;
    if (cap < 26)
        return FX_ID_NO_SPACE;
    uint64_t high = be64(id->bytes), low = be64(id->bytes + 8);
    for (unsigned i = 0; i < 26; ++i) {
        unsigned shift = 5 * (25 - i);
        uint64_t digit;
        if (shift >= 64)
            digit = high >> (shift - 64);
        else {
            digit = low >> shift;
            if (shift > 59)
                digit |= high << (64 - shift);
        }
        out[i] = (uint8_t)alphabet[digit & 31];
    }
    return 0;
}
int fx_id_base32_decode(fx_id_uuid *out, const uint8_t *text, size_t n) {
    if (!out || !valid(text, n))
        return FX_ID_INVALID_ARGUMENT;
    if (n != 26)
        return FX_ID_INVALID_LENGTH;
    unsigned first = base32_values[text[0]];
    if (!first)
        return FX_ID_INVALID_CHARACTER;
    if (first - 1 > 7)
        return FX_ID_SUFFIX_OVERFLOW;
    uint64_t high = 0, low = first - 1;
    for (size_t i = 1; i < 26; ++i) {
        unsigned d = base32_values[text[i]];
        if (!d)
            return FX_ID_INVALID_CHARACTER;
        high = high << 5 | low >> 59;
        low = low << 5 | (d - 1);
    }
    fx_id_uuid id;
    for (size_t i = 0; i < 8; ++i) {
        id.bytes[i] = (uint8_t)(high >> (56 - 8 * i));
        id.bytes[8 + i] = (uint8_t)(low >> (56 - 8 * i));
    }
    *out = id;
    return 0;
}
int fx_id_prefix_check(const uint8_t *p, size_t n) {
    if (!valid(p, n))
        return FX_ID_INVALID_ARGUMENT;
    if (n > 63)
        return FX_ID_PREFIX_TOO_LONG;
    if (!n)
        return 0;
    if (p[0] == '_' || p[n - 1] == '_')
        return FX_ID_INVALID_PREFIX;
    for (size_t i = 0; i < n; ++i)
        if (!(p[i] >= 'a' && p[i] <= 'z') && p[i] != '_')
            return FX_ID_INVALID_PREFIX;
    return 0;
}
int fx_id_typeid_init(fx_id_typeid *out, const uint8_t *prefix, size_t n, const fx_id_uuid *uuid) {
    if (!out || !uuid)
        return FX_ID_INVALID_ARGUMENT;
    int rc = fx_id_prefix_check(prefix, n);
    if (rc)
        return rc;
    fx_id_typeid id = {{0}, 0, {{0}}};
    if (n)
        memcpy(id.prefix_bytes, prefix, n);
    id.prefix_len = (uint8_t)n;
    id.uuid = *uuid;
    *out = id;
    return 0;
}
/* fx_id_typeid_parse, where a prefix equal to known - one already checked - is
   not checked again. */
static int parse_typeid(fx_id_typeid *out, const uint8_t *text, size_t n, const uint8_t *known,
                        size_t known_len) {
    size_t cut = SIZE_MAX;
    for (size_t i = n; i > 0; --i)
        if (text[i - 1] == '_') {
            cut = i - 1;
            break;
        }
    size_t prefix_len = cut == SIZE_MAX ? 0 : cut;
    if (cut == 0)
        return FX_ID_INVALID_PREFIX;
    if (!known || prefix_len != known_len || (prefix_len && memcmp(text, known, prefix_len))) {
        int rc = fx_id_prefix_check(text, prefix_len);
        if (rc)
            return rc;
    }
    size_t offset = cut == SIZE_MAX ? 0 : cut + 1;
    if (n - offset != 26)
        return FX_ID_INVALID_SUFFIX;
    fx_id_typeid id = {{0}, 0, {{0}}};
    int rc = fx_id_base32_decode(&id.uuid, text + offset, 26);
    if (rc)
        return rc == FX_ID_SUFFIX_OVERFLOW ? rc : FX_ID_INVALID_SUFFIX;
    if (prefix_len)
        memcpy(id.prefix_bytes, text, prefix_len);
    id.prefix_len = (uint8_t)prefix_len;
    *out = id;
    return 0;
}
int fx_id_typeid_parse(fx_id_typeid *out, const uint8_t *text, size_t n) {
    if (!out || !valid(text, n))
        return FX_ID_INVALID_ARGUMENT;
    return parse_typeid(out, text, n, NULL, 0);
}
static int type_valid(const fx_id_typeid *id) {
    return id && id->prefix_len <= 63 && !fx_id_prefix_check(id->prefix_bytes, id->prefix_len);
}
int fx_id_typeid_has_prefix(const fx_id_typeid *id, const uint8_t *p, size_t n) {
    return type_valid(id) && valid(p, n) && n == id->prefix_len &&
           (!n || !memcmp(id->prefix_bytes, p, n));
}
int fx_id_typeid_parse_kind(fx_id_typeid *out, const uint8_t *text, size_t n, const uint8_t *prefix,
                          size_t pn) {
    if (!out || !valid(prefix, pn))
        return FX_ID_INVALID_ARGUMENT;
    int prefix_status = fx_id_prefix_check(prefix, pn);
    if (prefix_status)
        return prefix_status;
    if (!valid(text, n))
        return FX_ID_INVALID_ARGUMENT;
    fx_id_typeid id;
    int rc = parse_typeid(&id, text, n, prefix, pn);
    if (rc)
        return rc;
    if (id.prefix_len != pn || (pn && memcmp(id.prefix_bytes, prefix, pn)))
        return FX_ID_WRONG_PREFIX;
    *out = id;
    return 0;
}
int fx_id_typeid_format(uint8_t *out, size_t cap, const fx_id_typeid *id, size_t *written) {
    if (!written || !valid(out, cap) || !type_valid(id))
        return FX_ID_INVALID_ARGUMENT;
    size_t n = id->prefix_len ? 1 + id->prefix_len : 0;
    if (cap < n + 26)
        return FX_ID_NO_SPACE;
    uint8_t text[90];
    if (id->prefix_len) {
        memcpy(text, id->prefix_bytes, id->prefix_len);
        text[id->prefix_len] = '_';
    }
    int rc = fx_id_base32_encode(text + n, 26, &id->uuid);
    if (rc)
        return rc;
    memcpy(out, text, n + 26);
    *written = n + 26;
    return 0;
}
int fx_id_typeid_compare(const fx_id_typeid *a, const fx_id_typeid *b) {
    if (!type_valid(a) || !type_valid(b))
        return 0;
    int order = compare(a->prefix_bytes, a->prefix_len, b->prefix_bytes, b->prefix_len);
    return order ? order : fx_id_uuid_compare(&a->uuid, &b->uuid);
}
uint64_t fx_id_typeid_hash(const fx_id_typeid *id) {
    if (!type_valid(id))
        return 0;
    uint8_t bytes[79];
    memcpy(bytes, id->prefix_bytes, id->prefix_len);
    memcpy(bytes + id->prefix_len, id->uuid.bytes, 16);
    return hash_bytes(bytes, id->prefix_len + 16);
}
uint64_t fx_id_handle_make(uint32_t index, uint32_t generation) {
    return (uint64_t)generation << 32 | index;
}
uint32_t fx_id_handle_index(uint64_t h) { return (uint32_t)h; }
uint32_t fx_id_handle_generation(uint64_t h) { return (uint32_t)(h >> 32); }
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
int fx_id_handle_format(uint8_t *out, size_t cap, uint64_t h, size_t *written) {
    if (!written || !valid(out, cap))
        return FX_ID_INVALID_ARGUMENT;
    uint8_t temp[22];
    size_t n;
    if (!fx_id_handle_generation(h)) {
        memcpy(temp, "#none", 5);
        n = 5;
    } else {
        temp[0] = '#';
        n = 1 + decimal(temp + 1, fx_id_handle_index(h));
        temp[n++] = 'v';
        n += decimal(temp + n, fx_id_handle_generation(h));
    }
    if (cap < n)
        return FX_ID_NO_SPACE;
    memcpy(out, temp, n);
    *written = n;
    return 0;
}

static int table_valid(const fx_id_table *t) {
    if (!t || t->capacity > UINT32_MAX || t->count > t->capacity || t->live > t->count ||
        !valid(t->slots, t->capacity) || t->stride < 4 || t->capacity > SIZE_MAX / t->stride)
        return 0;
    size_t a = t->generation_offset, b = t->next_offset, c = t->occupied_offset;
    if (a > t->stride - 4 || b > t->stride - 4 || c > t->stride - 4)
        return 0;
    if ((a < b ? b - a : a - b) < 4 || (a < c ? c - a : a - c) < 4 || (b < c ? c - b : b - c) < 4)
        return 0;
    return t->first_free == FX_ID_END || t->first_free < t->count;
}
#define meta fx_id_table_meta_unchecked
#define set_meta fx_id_table_set_meta_unchecked
void fx_id_table_init(fx_id_table *t, fx_id_slot *slots, size_t capacity) {
    if (!t)
        return;
    memset(t, 0, sizeof(*t));
    t->slots = slots;
    t->capacity = capacity;
    t->stride = sizeof(fx_id_slot);
    t->generation_offset = offsetof(fx_id_slot, generation);
    t->next_offset = offsetof(fx_id_slot, next_free);
    t->occupied_offset = offsetof(fx_id_slot, occupied);
    t->first_free = FX_ID_END;
}
int fx_id_table_add(fx_id_table *t, uint64_t *handle) {
    if (!handle || !table_valid(t))
        return FX_ID_INVALID_ARGUMENT;
    return fx_id_table_add_unchecked(t, handle);
}
int fx_id_table_contains(const fx_id_table *t, uint64_t handle) {
    if (!table_valid(t))
        return 0;
    return fx_id_table_contains_unchecked(t, handle);
}
static uint32_t next_generation(uint32_t gen) { return gen == UINT32_MAX ? 1 : gen + 1; }
int fx_id_table_remove(fx_id_table *t, uint64_t handle) {
    if (!table_valid(t))
        return FX_ID_INVALID_ARGUMENT;
    return fx_id_table_remove_unchecked(t, handle);
}
int fx_id_table_clear(fx_id_table *t) {
    if (!table_valid(t))
        return FX_ID_INVALID_ARGUMENT;
    t->first_free = FX_ID_END;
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
int fx_id_table_next(const fx_id_table *t, size_t *cursor, uint64_t *handle) {
    if (!cursor || !handle || !table_valid(t))
        return FX_ID_INVALID_ARGUMENT;
    return fx_id_table_next_unchecked(t, cursor, handle);
}
