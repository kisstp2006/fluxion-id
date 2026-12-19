// SPDX-License-Identifier: MIT OR Apache-2.0
const std = @import("std");
const testing = std.testing;
const ids = @import("fluxion_id");
const Uuid = ids.Uuid;
const TypeId = ids.TypeId;
const Handle = ids.Handle;
const Table = ids.Table;
const Kind = ids.Kind;
const handle = ids.handle;
const random = ids.random;
const sortable = ids.sortable;
const parse = ids.parse;
test "the pieces compose" {
    // One asset, named three ways at once: by the id its source file carries,
    // by the text a person sees, and by the slot it lives in this run.
    const Asset = struct {
        id: TypeId,
        name: []const u8,
    };
    const Mesh = TypeId.Kind("mesh");

    var prng: std.Random.DefaultPrng = .init(0xA55E7);
    const rng = prng.random();
    const built_at: i64 = 1_700_000_000_000;

    var assets: Table(Asset) = .empty;
    defer assets.deinit(testing.allocator);

    // The source file's id is derived from its path, so a rebuild that
    // touches nothing else produces the same id again.
    const project = Uuid.parseComptime("2f8a1c40-6d3e-4b17-9f22-c1a5e7b90d34");
    const hull_uuid = Uuid.fromName(project, "models/hull.glb");
    try testing.expect(hull_uuid.eql(Uuid.fromName(project, "models/hull.glb")));

    const hull = try assets.add(testing.allocator, .{
        .id = Mesh.of(hull_uuid),
        .name = "hull",
    });
    const wing = try assets.add(testing.allocator, .{
        .id = Mesh.sortable(rng, built_at),
        .name = "wing",
    });

    // The handle resolves to the asset, and the asset's text form parses back
    // into the same id.
    var buf: [TypeId.max_string_len]u8 = undefined;
    const printed = assets.get(hull).?.id.toString(&buf);
    try testing.expect((try Mesh.parse(printed)).eql(Mesh.of(hull_uuid)));
    try testing.expectError(error.WrongPrefix, TypeId.Kind("texture").parse(printed));

    // The wing goes. Its uuid and text form are as good as they ever were -
    // they name a thing, not a slot - but the handle stops resolving.
    const removed = assets.remove(wing).?;
    try testing.expect(assets.get(wing) == null);
    try testing.expectEqual(@as(?i64, built_at), removed.id.timestamp());
    try testing.expect(assets.get(hull) != null);

    // And the slot comes back with its generation moved on, so the old handle
    // does not quietly find the new occupant.
    const cockpit = try assets.add(testing.allocator, .{
        .id = Mesh.sortable(rng, built_at + 1),
        .name = "cockpit",
    });
    try testing.expectEqual(wing.index, cockpit.index);
    try testing.expect(assets.get(wing) == null);
    try testing.expectEqualStrings("cockpit", assets.get(cockpit).?.name);

    // Time order survives the round trip through text, which is what makes
    // "the newest first" a sort rather than a query.
    try testing.expect(removed.id.lessThan(assets.get(cockpit).?.id));
}

test "shorthands" {
    var prng: std.Random.DefaultPrng = .init(7);
    const rng = prng.random();

    try testing.expectEqual(@as(u4, 4), random(rng).version());
    try testing.expectEqual(@as(u4, 7), sortable(rng, 1_700_000_000_000).version());
    try testing.expectEqual(
        @as(?i64, 1_700_000_000_000),
        sortable(rng, 1_700_000_000_000).timestamp(),
    );

    const text = "f81d4fae-7dec-11d0-a765-00a0c91e6bf6";
    try testing.expect((try parse(text)).eql(try Uuid.parse(text)));
    try testing.expectError(error.InvalidCharacter, parse("nope"));
    try testing.expectError(error.InvalidLength, parse("f81d4fae"));

    try testing.expect(Handle(u32) == handle.Handle(u32));
    try testing.expect(Table(u32) == handle.Table(u32));
    try testing.expect(Kind("user") == TypeId.Kind("user"));
}
