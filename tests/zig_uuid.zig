// SPDX-License-Identifier: MIT OR Apache-2.0
const std = @import("std");
const testing = std.testing;
const Uuid = @import("fluxion_id").Uuid;
const nil = Uuid.nil;
const max = Uuid.max;
const urn_prefix = Uuid.urn_prefix;
const Variant = Uuid.Variant;
const Clock = Uuid.Clock;
const namespaces = Uuid.namespaces;
const parse = Uuid.parse;
const parseComptime = Uuid.parseComptime;
const fromBytes = Uuid.fromBytes;
const fromInt = Uuid.fromInt;
const random = Uuid.random;
const sortable = Uuid.sortable;
const fromName = Uuid.fromName;
const sample_text = "f81d4fae-7dec-11d0-a765-00a0c91e6bf6";
const sample_bytes = [16]u8{
    0xF8, 0x1D, 0x4F, 0xAE, 0x7D, 0xEC, 0x11, 0xD0,
    0xA7, 0x65, 0x00, 0xA0, 0xC9, 0x1E, 0x6B, 0xF6,
};

test "parse and print the canonical form" {
    const id = try parse(sample_text);
    try testing.expectEqualSlices(u8, &sample_bytes, &id.bytes);
    try testing.expectEqualStrings(sample_text, &id.toString());
    try testing.expectFmt(sample_text, "{f}", .{id});
    try testing.expectEqualStrings(urn_prefix ++ sample_text, &id.toUrn());
}

test "parse is forgiving about punctuation and case" {
    const id = try parse(sample_text);
    const spellings = [_][]const u8{
        sample_text,
        "F81D4FAE-7DEC-11D0-A765-00A0C91E6BF6",
        "f81d4fae7dec11d0a76500a0c91e6bf6",
        "{f81d4fae-7dec-11d0-a765-00a0c91e6bf6}",
        "{F81D4FAE7DEC11D0A76500A0C91E6BF6}",
        "f8-1d-4f-ae-7d-ec-11-d0-a7-65-00-a0-c9-1e-6b-f6",
        "urn:uuid:f81d4fae-7dec-11d0-a765-00a0c91e6bf6",
        "URN:UUID:F81D4FAE-7DEC-11D0-A765-00A0C91E6BF6",
    };
    for (spellings) |text| {
        try testing.expect(id.eql(try parse(text)));
    }
    // But printing always gives the one spelling back.
    try testing.expectEqualStrings(sample_text, &(try parse(spellings[1])).toString());
    try testing.expectEqualStrings(
        "F81D4FAE-7DEC-11D0-A765-00A0C91E6BF6",
        &id.toStringCase(.upper),
    );
}

test "malformed text" {
    try testing.expectError(error.InvalidLength, parse(""));
    try testing.expectError(error.InvalidLength, parse("f81d4fae"));
    try testing.expectError(error.InvalidLength, parse(sample_text ++ "00"));
    try testing.expectError(error.InvalidLength, parse("f81d4fae-7dec-11d0-a765-00a0c91e6bf"));
    try testing.expectError(error.InvalidCharacter, parse("g81d4fae-7dec-11d0-a765-00a0c91e6bf6"));
    try testing.expectError(error.InvalidCharacter, parse("f81d4fae 7dec 11d0 a765 00a0c91e6bf6"));
    try testing.expectError(error.InvalidCharacter, parse(urn_prefix ++ sample_text ++ "!"));
    // A great many digits, caught before anything is written past the end.
    try testing.expectError(error.InvalidLength, parse(&@as([64:0]u8, @splat('f'))));
}

test "nil and max" {
    try testing.expect(nil.isNil());
    try testing.expect(max.isMax());
    try testing.expect(!nil.isMax());
    try testing.expectEqualStrings("00000000-0000-0000-0000-000000000000", &nil.toString());
    try testing.expectEqualStrings("ffffffff-ffff-ffff-ffff-ffffffffffff", &max.toString());
    try testing.expect((try parse("00000000-0000-0000-0000-000000000000")).isNil());
    try testing.expect(!(try parse(sample_text)).isNil());
}

test "round trip through bytes and integers" {
    const id = try parse(sample_text);
    try testing.expect(id.eql(fromBytes(id.bytes)));
    try testing.expect(id.eql(fromInt(id.toInt())));
    try testing.expectEqual(@as(u128, 0xF81D4FAE7DEC11D0A76500A0C91E6BF6), id.toInt());

    // The stored order is the printed order, so a memcpy to disk reads back.
    try testing.expectEqual(@as(u8, 0xF8), id.bytes[0]);
}

test "random ids are version 4 and distinct" {
    var prng: std.Random.DefaultPrng = .init(0x5EED);
    const rng = prng.random();

    var seen: std.AutoHashMapUnmanaged(Uuid, void) = .empty;
    defer seen.deinit(testing.allocator);

    for (0..1000) |_| {
        const id = random(rng);
        try testing.expectEqual(@as(u4, 4), id.version());
        try testing.expectEqual(Variant.rfc9562, id.variant());
        try testing.expect(id.timestamp() == null);
        try testing.expect(!id.isNil());
        try seen.put(testing.allocator, id, {});
    }
    try testing.expectEqual(@as(usize, 1000), seen.count());
}

test "sortable ids carry the time and sort by it" {
    var prng: std.Random.DefaultPrng = .init(0x7777);
    const rng = prng.random();

    const start: i64 = 1_700_000_000_000;
    var previous = sortable(rng, start);
    try testing.expectEqual(@as(u4, 7), previous.version());
    try testing.expectEqual(Variant.rfc9562, previous.variant());
    try testing.expectEqual(@as(?i64, start), previous.timestamp());

    // A millisecond later is a larger id, whatever chance did with the tail.
    for (1..500) |step| {
        const at = start + @as(i64, @intCast(step));
        const id = sortable(rng, at);
        try testing.expectEqual(@as(?i64, at), id.timestamp());
        try testing.expect(previous.lessThan(id));
        previous = id;
    }
}

test "sortable saturates rather than wrapping" {
    var prng: std.Random.DefaultPrng = .init(1);
    const rng = prng.random();

    // Before the epoch there is nothing to write.
    try testing.expectEqual(@as(?i64, 0), sortable(rng, -1).timestamp());
    try testing.expectEqual(@as(?i64, 0), sortable(rng, std.math.minInt(i64)).timestamp());

    // Past the top of the field, the largest millisecond it can hold - not a
    // small one that would read as the 1970s.
    const ceiling: i64 = std.math.maxInt(u48);
    try testing.expectEqual(@as(?i64, ceiling), sortable(rng, ceiling + 1).timestamp());
    try testing.expectEqual(@as(?i64, ceiling), sortable(rng, std.math.maxInt(i64)).timestamp());
}

test "Clock ascends within a millisecond, and across a clock that steps back" {
    var prng: std.Random.DefaultPrng = .init(0xC10C);
    const rng = prng.random();

    var clock: Clock = .init;
    const at: i64 = 1_700_000_000_000;

    // A thousand ids in one millisecond, each after the last.
    var previous = clock.next(rng, at);
    for (0..1000) |_| {
        const id = clock.next(rng, at);
        try testing.expect(previous.lessThan(id));
        try testing.expectEqual(@as(u4, 7), id.version());
        previous = id;
    }

    // The clock steps backwards by a second. The ids do not.
    for (0..100) |_| {
        const id = clock.next(rng, at - 1000);
        try testing.expect(previous.lessThan(id));
        previous = id;
    }

    // And time moving on again is picked straight up.
    const later = clock.next(rng, at + 5);
    try testing.expect(previous.lessThan(later));
    try testing.expectEqual(@as(?i64, at + 5), later.timestamp());
}

test "Clock keeps ascending when the counter runs out" {
    var prng: std.Random.DefaultPrng = .init(2);
    const rng = prng.random();

    // Start with the counter as high as it goes, so the next id has to borrow
    // a millisecond from the future.
    var clock: Clock = .{ .last_ms = 1_000, .counter = std.math.maxInt(u12) };
    const first = clock.next(rng, 1_000);
    try testing.expectEqual(@as(?i64, 1_001), first.timestamp());

    var previous = first;
    for (0..10_000) |_| {
        const id = clock.next(rng, 1_000);
        try testing.expect(previous.lessThan(id));
        previous = id;
    }
}

test "fromName gives the same id every time" {
    // A namespace of this project's own, not one of the RFC's.
    const assets = parseComptime("2f8a1c40-6d3e-4b17-9f22-c1a5e7b90d34");
    const cursor = fromName(assets, "textures/ui/cursor.png");

    try testing.expect(cursor.eql(fromName(assets, "textures/ui/cursor.png")));
    try testing.expectEqual(@as(u4, 5), cursor.version());
    try testing.expectEqual(Variant.rfc9562, cursor.variant());

    // A different name, or the same name in a different namespace, is a
    // different id.
    try testing.expect(!cursor.eql(fromName(assets, "textures/ui/cursor2.png")));
    try testing.expect(!cursor.eql(fromName(namespaces.dns, "textures/ui/cursor.png")));
}

test "fromName matches the RFC's own example" {
    // RFC 9562 appendix: the DNS namespace over "www.example.com".
    const id = fromName(namespaces.dns, "www.example.com");
    try testing.expectEqualStrings("2ed6657d-e927-568b-95e1-2665a8aea6a2", &id.toString());
}

test "namespaces are parsed at compile time" {
    try testing.expectEqualStrings(
        "6ba7b810-9dad-11d1-80b4-00c04fd430c8",
        &namespaces.dns.toString(),
    );
    const mine = parseComptime(sample_text);
    try testing.expect(mine.eql(try parse(sample_text)));
}

test "variants other than the RFC's are recognised, not minted" {
    const at = struct {
        fn variantOf(comptime text: []const u8) Variant {
            return parseComptime(text).variant();
        }
    };
    try testing.expectEqual(Variant.ncs, at.variantOf("00000000-0000-0000-0000-000000000000"));
    try testing.expectEqual(Variant.rfc9562, at.variantOf("00000000-0000-0000-8000-000000000000"));
    try testing.expectEqual(Variant.microsoft, at.variantOf("00000000-0000-0000-c000-000000000000"));
    try testing.expectEqual(Variant.reserved, at.variantOf("00000000-0000-0000-e000-000000000000"));
    try testing.expectEqual(Variant.reserved, max.variant());
}

test "ordering and hashing" {
    const a = try parse("00000000-0000-0000-0000-000000000001");
    const b = try parse("00000000-0000-0000-0000-000000000002");

    try testing.expect(a.lessThan(b));
    try testing.expect(!b.lessThan(a));
    try testing.expectEqual(std.math.Order.lt, a.order(b));
    try testing.expectEqual(std.math.Order.eq, a.order(a));
    try testing.expectEqual(a.hash(), (try parse("00000000-0000-0000-0000-000000000001")).hash());

    // Byte order is numeric order, so sorting ids sorts their values.
    var ids = [_]Uuid{ b, nil, a, max };
    std.mem.sort(Uuid, &ids, {}, struct {
        fn lt(_: void, x: Uuid, y: Uuid) bool {
            return x.lessThan(y);
        }
    }.lt);
    try testing.expect(ids[0].isNil());
    try testing.expect(ids[1].eql(a));
    try testing.expect(ids[2].eql(b));
    try testing.expect(ids[3].isMax());
}

test "works as a value and as a map key" {
    var map: std.AutoHashMapUnmanaged(Uuid, u32) = .empty;
    defer map.deinit(testing.allocator);

    const id = try parse(sample_text);
    try map.put(testing.allocator, id, 7);
    // The same id arrived at a different way must hit the same slot.
    try testing.expectEqual(@as(?u32, 7), map.get(try parse("F81D4FAE7DEC11D0A76500A0C91E6BF6")));
    try testing.expect(std.meta.eql(id, fromBytes(sample_bytes)));

    // It copies like an integer, so a copy is independent.
    var copy = id;
    copy.bytes[0] = 0;
    try testing.expectEqual(@as(u8, 0xF8), id.bytes[0]);
}

test "parse agrees with the plain reading of the digits, in every form" {
    // Dashes skipped, any other non-hex byte refused, exactly 32 digits: the
    // canonical form, its uppercase, compact and URN forms, and each damaged
    // in a byte or two.
    var prng: std.Random.DefaultPrng = .init(0x9A85E);
    const rng = prng.random();
    for (0..20000) |round| {
        var bytes: [16]u8 = undefined;
        rng.bytes(&bytes);
        const id = fromBytes(bytes);
        var buffer: [45]u8 = undefined;
        const text: []u8 = switch (round % 4) {
            0, 1 => blk: {
                buffer[0..36].* = id.toStringCase(if (round % 4 == 0) .lower else .upper);
                break :blk buffer[0..36];
            },
            2 => blk: {
                const dashed = id.toString();
                var n: usize = 0;
                for (dashed) |c| if (c != '-') {
                    buffer[n] = c;
                    n += 1;
                };
                break :blk buffer[0..n];
            },
            else => blk: {
                buffer = id.toUrn();
                break :blk buffer[0..45];
            },
        };
        try testing.expect((try parse(text)).eql(id));
        const body = if (round % 4 == 3) text[9..] else text;
        for (0..1 + round % 2) |_| body[rng.uintLessThan(usize, body.len)] = switch (rng.uintLessThan(u8, 4)) {
            0 => '-',
            1 => "0123456789abcdefABCDEF"[rng.uintLessThan(usize, 22)],
            else => rng.int(u8),
        };
        var digits: usize = 0;
        var value: u128 = 0;
        const expected: Uuid.ParseError!Uuid = for (body) |c| {
            if (c == '-') continue;
            const digit = std.fmt.charToDigit(c, 16) catch break error.InvalidCharacter;
            if (digits == 32) break error.InvalidLength;
            value = value << 4 | digit;
            digits += 1;
        } else if (digits != 32) error.InvalidLength else fromInt(value);
        if (body.len >= 2 and body[0] == '{' and body[body.len - 1] == '}') continue; // braces: another form
        if (expected) |want| {
            try testing.expect((try parse(text)).eql(want));
        } else |err| try testing.expectError(err, parse(text));
    }
}

test "fromName is SHA-1 over the namespace and the name" {
    var prng: std.Random.DefaultPrng = .init(0x5A1);
    const rng = prng.random();
    var name: [300]u8 = undefined;
    for (0..2000) |round| {
        const len = round % 300;
        rng.bytes(name[0..len]);
        var ns_bytes: [16]u8 = undefined;
        rng.bytes(&ns_bytes);
        var sha: std.crypto.hash.Sha1 = .init(.{});
        sha.update(&ns_bytes);
        sha.update(name[0..len]);
        var digest: [20]u8 = undefined;
        sha.final(&digest);
        var expected = digest[0..16].*;
        expected[6] = (expected[6] & 0x0F) | 0x50;
        expected[8] = (expected[8] & 0x3F) | 0x80;
        try testing.expectEqualSlices(u8, &expected, &fromName(fromBytes(ns_bytes), name[0..len]).bytes);
    }
}
