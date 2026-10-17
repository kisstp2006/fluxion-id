// SPDX-License-Identifier: CC0-1.0
const std = @import("std");
const testing = std.testing;
const Uuid = @import("fluxion_id").Uuid;
const TypeId = @import("fluxion_id").TypeId;
const alphabet = "0123456789abcdefghjkmnpqrstvwxyz";
const encoded_len = 26;
fn encode(bytes: [16]u8) [26]u8 {
    return (TypeId.init("", .fromBytes(bytes)) catch unreachable).suffix();
}
fn decode(text: *const [26]u8) error{ InvalidCharacter, Overflow }![16]u8 {
    const value = TypeId.parse(text) catch |err| switch (err) {
        error.SuffixOverflow => return error.Overflow,
        else => return error.InvalidCharacter,
    };
    return value.uuid.bytes;
}
fn isValid(text: *const [26]u8) bool {
    _ = decode(text) catch return false;
    return true;
}
test "round trip" {
    var prng: std.Random.DefaultPrng = .init(0xB32);
    const rng = prng.random();

    for (0..1000) |_| {
        var bytes: [16]u8 = undefined;
        rng.bytes(&bytes);
        const text = encode(bytes);
        try testing.expectEqualSlices(u8, &bytes, &(try decode(&text)));
    }
}

test "the ends of the range" {
    const zero: [16]u8 = @splat(0);
    const ones: [16]u8 = @splat(0xFF);

    try testing.expectEqualStrings("00000000000000000000000000", &encode(zero));
    try testing.expectEqualStrings("7zzzzzzzzzzzzzzzzzzzzzzzzz", &encode(ones));
    try testing.expectEqualSlices(u8, &zero, &(try decode("00000000000000000000000000")));
    try testing.expectEqualSlices(u8, &ones, &(try decode("7zzzzzzzzzzzzzzzzzzzzzzzzz")));

    // One past the top: 26 digits that name 2^128 or more.
    try testing.expectError(error.Overflow, decode("8zzzzzzzzzzzzzzzzzzzzzzzzz"));
    try testing.expectError(error.Overflow, decode("80000000000000000000000000"));
    try testing.expectError(error.Overflow, decode("zzzzzzzzzzzzzzzzzzzzzzzzzz"));
}

test "the alphabet is exactly Crockford's, and only in lowercase" {
    try testing.expectEqual(@as(usize, 32), alphabet.len);
    for ("ilou") |c| {
        try testing.expect(std.mem.indexOfScalar(u8, alphabet, c) == null);
    }

    // Uppercase is not a second spelling of the same id.
    try testing.expectError(error.InvalidCharacter, decode("0000000000000000000000000Z"));
    try testing.expectError(error.InvalidCharacter, decode("0000000000000000000000000i"));
    try testing.expectError(error.InvalidCharacter, decode("0000000000000000000000000 "));
    try testing.expectError(error.InvalidCharacter, decode("-0000000000000000000000000"));
}

test "text order is byte order" {
    var prng: std.Random.DefaultPrng = .init(0x0D3E);
    const rng = prng.random();

    for (0..1000) |_| {
        var a: [16]u8 = undefined;
        var b: [16]u8 = undefined;
        rng.bytes(&a);
        rng.bytes(&b);

        const text_order = std.mem.order(u8, &encode(a), &encode(b));
        try testing.expectEqual(std.mem.order(u8, &a, &b), text_order);
    }

    // Which is what makes a timestamped id sort by time once it is text.
    var early: [16]u8 = @splat(0);
    var late: [16]u8 = @splat(0);
    std.mem.writeInt(u48, early[0..6], 1_700_000_000_000, .big);
    std.mem.writeInt(u48, late[0..6], 1_700_000_000_001, .big);
    try testing.expect(std.mem.lessThan(u8, &encode(early), &encode(late)));
}

test "every digit decodes to its position" {
    for (alphabet, 0..) |c, i| {
        var text: [encoded_len]u8 = @splat('0');
        text[encoded_len - 1] = c;
        const bytes = try decode(&text);
        try testing.expectEqual(@as(u128, i), std.mem.readInt(u128, &bytes, .big));
    }
    try testing.expect(isValid("00000000000000000000000000"));
    try testing.expect(!isValid("i0000000000000000000000000"));
}
