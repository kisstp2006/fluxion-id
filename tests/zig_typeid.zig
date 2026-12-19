// SPDX-License-Identifier: MIT OR Apache-2.0
const std = @import("std");
const testing = std.testing;
const TypeId = @import("fluxion_id").TypeId;
const Uuid = @import("fluxion_id").Uuid;
const max_string_len = TypeId.max_string_len;
const max_prefix_len = TypeId.max_prefix_len;
const init = TypeId.init;
const parse = TypeId.parse;
const parseComptime = TypeId.parseComptime;
const Kind = TypeId.Kind;
/// The example from the TypeID specification.
const sample_text = "prefix_01h455vb4pex5vsknk084sn02q";
const sample_uuid = "01890a5d-ac96-774b-bcce-b302099a8057";

fn expectPrints(expected: []const u8, id: TypeId) !void {
    var buf: [max_string_len]u8 = undefined;
    try testing.expectEqualStrings(expected, id.toString(&buf));
    try testing.expectFmt(expected, "{f}", .{id});
    try testing.expectEqual(expected.len, id.stringLen());
}

test "the specification's own example" {
    const id = try parse(sample_text);
    try testing.expectEqualStrings("prefix", id.prefix());
    try testing.expectEqualStrings(sample_uuid, &id.uuid.toString());
    try expectPrints(sample_text, id);

    // And the other way round.
    const built = try init("prefix", .parseComptime(sample_uuid));
    try testing.expect(built.eql(id));
    try expectPrints(sample_text, built);
}

test "an id with no prefix has no underscore either" {
    const id = try init("", .nil);
    try expectPrints("00000000000000000000000000", id);
    try testing.expectEqualStrings("", id.prefix());

    const read_back = try parse("00000000000000000000000000");
    try testing.expect(read_back.eql(id));
    try testing.expect(read_back.uuid.isNil());
}

test "prefixes may contain underscores, and the split is at the last one" {
    const id = try parse("db_user_01h455vb4pex5vsknk084sn02q");
    try testing.expectEqualStrings("db_user", id.prefix());
    try testing.expectEqualStrings(sample_uuid, &id.uuid.toString());
    try expectPrints("db_user_01h455vb4pex5vsknk084sn02q", id);

    const long = &@as([max_prefix_len:0]u8, @splat('a'));
    try expectPrints(long ++ "_00000000000000000000000000", try init(long, .nil));
}

test "bad prefixes" {
    try testing.expectError(error.PrefixTooLong, init(&@as([max_prefix_len + 1:0]u8, @splat('a')), .nil));
    try testing.expectError(error.InvalidPrefix, init("_user", .nil));
    try testing.expectError(error.InvalidPrefix, init("user_", .nil));
    try testing.expectError(error.InvalidPrefix, init("User", .nil));
    try testing.expectError(error.InvalidPrefix, init("user2", .nil));
    try testing.expectError(error.InvalidPrefix, init("user-name", .nil));
    try testing.expectError(error.InvalidPrefix, init("user name", .nil));

    // The same rules on the way in from text.
    try testing.expectError(error.InvalidPrefix, parse("_01h455vb4pex5vsknk084sn02q"));
    try testing.expectError(error.InvalidPrefix, parse("User_01h455vb4pex5vsknk084sn02q"));
    try testing.expectError(
        error.PrefixTooLong,
        parse(&@as([max_prefix_len + 1:0]u8, @splat('a')) ++ "_01h455vb4pex5vsknk084sn02q"),
    );
}

test "bad suffixes" {
    try testing.expectError(error.InvalidSuffix, parse(""));
    try testing.expectError(error.InvalidSuffix, parse("user_"));
    try testing.expectError(error.InvalidSuffix, parse("user_01h455vb4pex5vsknk084sn02"));
    try testing.expectError(error.InvalidSuffix, parse("user_01h455vb4pex5vsknk084sn02qq"));
    // `i`, `l`, `o` and `u` are not digits, and neither is uppercase.
    try testing.expectError(error.InvalidSuffix, parse("user_01h455vb4pex5vsknk084sn02i"));
    try testing.expectError(error.InvalidSuffix, parse("user_01H455VB4PEX5VSKNK084SN02Q"));
    // Twenty-six good digits naming more than 128 bits.
    try testing.expectError(error.SuffixOverflow, parse("user_8zzzzzzzzzzzzzzzzzzzzzzzzz"));
}

test "round trip, over ids that are not all zeroes" {
    var prng: std.Random.DefaultPrng = .init(0x71D);
    const rng = prng.random();
    var buf: [max_string_len]u8 = undefined;

    for (0..1000) |step| {
        const id = try init("asset", .sortable(rng, 1_700_000_000_000 + @as(i64, @intCast(step))));
        const printed = id.toString(&buf);
        const read_back = try parse(printed);
        try testing.expect(read_back.eql(id));
        try testing.expect(std.meta.eql(read_back, id));
        try testing.expectEqual(id.timestamp(), read_back.timestamp());
    }
}

test "sorting the values is sorting the text" {
    var prng: std.Random.DefaultPrng = .init(0x5027);
    const rng = prng.random();

    const prefixes = [_][]const u8{ "", "a", "a_b", "ab", "user", "user_role", "z" };
    var ids: [prefixes.len * 4]TypeId = undefined;
    var at: usize = 0;
    for (prefixes) |prefix_text| {
        for (0..4) |step| {
            ids[at] = try init(prefix_text, .sortable(rng, 1_700_000_000_000 + @as(i64, @intCast(step))));
            at += 1;
        }
    }

    std.mem.sort(TypeId, &ids, {}, struct {
        fn lt(_: void, x: TypeId, y: TypeId) bool {
            return x.lessThan(y);
        }
    }.lt);

    // Printed in order, the strings are in order too - so a database that
    // sorts these as text agrees with one that sorts them as values.
    var previous: [max_string_len]u8 = undefined;
    var previous_len: usize = 0;
    for (ids) |id| {
        var buf: [max_string_len]u8 = undefined;
        const text = id.toString(&buf);
        try testing.expect(!std.mem.lessThan(u8, text, previous[0..previous_len]));
        @memcpy(previous[0..text.len], text);
        previous_len = text.len;
    }

    // The empty prefix sorts first, and within one kind the ids are in the
    // order they were made.
    try testing.expectEqualStrings("", ids[0].prefix());
    try testing.expect(ids[0].lessThan(ids[1]));
}

test "Kind fixes the prefix and refuses the others" {
    const User = Kind("user");
    const Order = Kind("order");

    var prng: std.Random.DefaultPrng = .init(0x11D);
    const rng = prng.random();

    const alice = User.sortable(rng, 1_700_000_000_000);
    try testing.expectEqualStrings("user", alice.prefix());
    try testing.expectEqual(@as(u4, 7), alice.uuid.version());
    try testing.expect(User.matches(alice));
    try testing.expect(!Order.matches(alice));

    var buf: [max_string_len]u8 = undefined;
    const text = alice.toString(&buf);
    try testing.expect((try User.parse(text)).eql(alice));
    try testing.expectError(error.WrongPrefix, Order.parse(text));

    // A malformed id is still malformed, whichever kind was expected.
    try testing.expectError(error.InvalidSuffix, User.parse("user_nope"));

    // And `of` puts this kind's prefix on an id from somewhere else.
    const imported = Order.of(.parseComptime(sample_uuid));
    try expectPrints("order_01h455vb4pex5vsknk084sn02q", imported);
}

test "parsed at compile time" {
    const id = parseComptime(sample_text);
    try testing.expectEqualStrings("prefix", id.prefix());
    try testing.expect(id.eql(try parse(sample_text)));
}

test "works as a value and as a map key" {
    var map: std.AutoHashMapUnmanaged(TypeId, u32) = .empty;
    defer map.deinit(testing.allocator);

    const id = try parse(sample_text);
    try map.put(testing.allocator, id, 7);
    try testing.expectEqual(@as(?u32, 7), map.get(try parse(sample_text)));

    // The padding is always zeroed, so equal ids are equal bytes - which is
    // what lets `AutoHashMap` hash the struct without help.
    try testing.expect(std.meta.eql(id, try init("prefix", .parseComptime(sample_uuid))));
    try testing.expectEqual(id.hash(), (try parse(sample_text)).hash());

    // A different kind of the same uuid is a different id.
    const other = try init("prefixx", .parseComptime(sample_uuid));
    try testing.expect(!other.eql(id));
    try testing.expect(other.hash() != id.hash());
    try testing.expect(map.get(other) == null);
}

test "Kind.parse answers what parse and the prefix check answer" {
    const Mesh = Kind("mesh");
    var prng: std.Random.DefaultPrng = .init(0x7D_C1D);
    const rng = prng.random();
    const prefixes = [_][]const u8{ "mesh", "mesg", "mes", "meshy", "", "me_sh", "_mesh", "Mesh", "mmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmm" };
    for (0..20000) |round| {
        var bytes: [16]u8 = undefined;
        rng.bytes(&bytes);
        const prefix_text = prefixes[rng.uintLessThan(usize, prefixes.len)];
        var buf: [max_string_len + 8]u8 = undefined;
        var suffix_text = (init("", .fromBytes(bytes)) catch unreachable).suffix();
        if (round % 7 == 0) suffix_text[0] = "0189abz"[rng.uintLessThan(usize, 7)];
        var text = std.fmt.bufPrint(&buf, "{s}{s}{s}", .{ prefix_text, if (prefix_text.len > 0 or round % 5 == 0) "_" else "", &suffix_text }) catch unreachable;
        if (round % 3 == 0) text[rng.uintLessThan(usize, text.len)] = "_Az0-"[rng.uintLessThan(usize, 5)];
        if (round % 11 == 0) text = text[0..rng.uintLessThan(usize, text.len + 1)];
        const expected: Mesh.ParseError!TypeId = if (parse(text)) |value|
            (if (value.hasPrefix("mesh")) value else error.WrongPrefix)
        else |err|
            err;
        if (expected) |want| {
            try testing.expect((try Mesh.parse(text)).eql(want));
        } else |err| try testing.expectError(err, Mesh.parse(text));
    }
}
