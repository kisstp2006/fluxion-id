// SPDX-License-Identifier: MIT OR Apache-2.0
const std = @import("std");
const id = @import("fluxion_id");
const t = std.testing;
test "frozen original Zig identifiers, hashes and seeded generation" {
    const data = @embedFile("legacy_ids.bin");
    try t.expectEqualStrings("FXID", data[0..4]);
    const count = std.mem.readInt(u32, data[4..8], .little);
    var name: [1024]u8 = undefined;
    for (&name, 0..) |*b, j| b.* = @truncate(j * 13 + 7);
    for (0..count) |i| {
        const row = data[8 + i * 138 ..][0..138];
        const uuid = id.Uuid.fromBytes(row[0..16].*);
        try t.expectEqualSlices(u8, row[16..32], &id.Uuid.fromName(uuid, name[0..i]).bytes);
        try t.expectEqual(std.mem.readInt(u64, row[32..40], .little), uuid.hash());
        var prefix: [63]u8 = undefined;
        const n = i % 64;
        for (prefix[0..n], 0..) |*b, j| b.* = if (j != 0 and j + 1 < n and j % 3 == 1) '_' else @as(u8, 'a') + @as(u8, @intCast((i + j) % 26));
        const typed = try id.TypeId.init(prefix[0..n], uuid);
        try t.expectEqual(std.mem.readInt(u64, row[40..48], .little), typed.hash());
        try t.expectEqualStrings(row[112..138], &typed.suffix());
        var prng: std.Random.DefaultPrng = .init(i);
        const rng = prng.random();
        const now: i64 = 1_700_000_000_000 + @as(i64, @intCast(i * 19));
        try t.expectEqualSlices(u8, row[48..64], &id.Uuid.random(rng).bytes);
        try t.expectEqualSlices(u8, row[64..80], &id.Uuid.sortable(rng, now).bytes);
        var clock: id.Uuid.Clock = .init;
        try t.expectEqualSlices(u8, row[80..96], &clock.next(rng, now).bytes);
        try t.expectEqualSlices(u8, row[96..112], &clock.next(rng, now - 100).bytes);
    }
}
test "constant literals agree with C parsing" {
    const text = "2ed6657d-e927-568b-95e1-2665a8aea6a2";
    const uuid = id.Uuid.parseComptime(text);
    try t.expect(uuid.eql(try id.Uuid.parse(text)));
    try t.expect(uuid.eql(id.Uuid.fromName(id.Uuid.namespaces.dns, "www.example.com")));
    const typed_text = "asset_01h455vb4pex5vsknk084sn02q";
    const typed = id.TypeId.parseComptime(typed_text);
    try t.expect(typed.eql(try id.TypeId.parse(typed_text)));
    try t.expect(id.Kind("asset").of(typed.uuid).eql(typed));
    inline for (.{
        "00000000000000000000000000000000",
        "URN:UUID:{FFFFFFFF-FFFF-FFFF-FFFF-FFFFFFFFFFFF}",
        "f8-1d-4f-ae-7d-ec-11-d0-a7-65-00-a0-c9-1e-6b-f6",
    }) |literal| {
        const constant = id.Uuid.parseComptime(literal);
        try t.expect(constant.eql(try id.Uuid.parse(literal)));
    }
    inline for (.{
        "00000000000000000000000000",
        "7zzzzzzzzzzzzzzzzzzzzzzzzz",
        "a__b_01h455vb4pex5vsknk084sn02q",
        &@as([63:0]u8, @splat('a')) ++ "_7zzzzzzzzzzzzzzzzzzzzzzzzz",
    }) |literal| {
        const constant = id.TypeId.parseComptime(literal);
        const runtime = try id.TypeId.parse(literal);
        try t.expect(std.meta.eql(constant, runtime));
    }
}
test "clock remains monotonic with clamped timestamps" {
    var prng: std.Random.DefaultPrng = .init(0);
    var clock: id.Uuid.Clock = .init;
    var previous = clock.next(prng.random(), -100);
    for (0..10000) |i| {
        const next = clock.next(prng.random(), -99 + @as(i64, @intCast(i % 90)));
        try t.expect(previous.lessThan(next));
        previous = next;
    }
}
