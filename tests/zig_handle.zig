// SPDX-License-Identifier: MIT OR Apache-2.0
const std = @import("std");
const testing = std.testing;
const ids = @import("fluxion_id");
const Handle = ids.Handle;
const Table = ids.Table;
const Mesh = struct {
    name: []const u8,
    triangles: u32 = 0,
};

const Texture = struct { name: []const u8 };

test "a handle is eight bytes, and zero means none" {
    try testing.expectEqual(@as(usize, 8), @sizeOf(Handle(Mesh)));
    try testing.expectEqual(@as(u64, 0), Handle(Mesh).none.toInt());
    try testing.expect(Handle(Mesh).none.isNone());
    try testing.expect(Handle(Mesh).fromInt(0).isNone());
    try testing.expect(std.mem.zeroes(Handle(Mesh)).isNone());

    const h: Handle(Mesh) = .{ .index = 7, .generation = 2 };
    try testing.expect(!h.isNone());
    try testing.expect(h.eql(.fromInt(h.toInt())));
    try testing.expectFmt("#7v2", "{f}", .{h});
    try testing.expectFmt("#none", "{f}", .{Handle(Mesh).none});

    // A struct holding one is a value, so a struct full of them is too.
    try testing.expect(std.meta.eql(h, Handle(Mesh){ .index = 7, .generation = 2 }));
}

test "handles to different types are different types" {
    try testing.expect(Handle(Mesh) != Handle(Texture));
    try testing.expect(Table(Mesh).Handle == Handle(Mesh));
    try testing.expect(Handle(Mesh).Target == Mesh);

    // They are the same eight bytes; it is the compiler that keeps them
    // apart, which is the whole point.
    try testing.expectEqual(@sizeOf(Handle(Mesh)), @sizeOf(Handle(Texture)));
}

test "add, get, remove" {
    var meshes: Table(Mesh) = .empty;
    defer meshes.deinit(testing.allocator);

    try testing.expectEqual(@as(usize, 0), meshes.count());

    const hull = try meshes.add(testing.allocator, .{ .name = "hull", .triangles = 1200 });
    const wing = try meshes.add(testing.allocator, .{ .name = "wing", .triangles = 300 });
    try testing.expectEqual(@as(usize, 2), meshes.count());

    try testing.expectEqualStrings("hull", meshes.get(hull).?.name);
    try testing.expectEqualStrings("wing", meshes.get(wing).?.name);
    try testing.expect(meshes.contains(hull));

    // The pointer is into the table, so writing through it sticks.
    meshes.get(hull).?.triangles = 1201;
    try testing.expectEqual(@as(u32, 1201), meshes.getConst(hull).?.triangles);

    const taken = meshes.remove(hull).?;
    try testing.expectEqualStrings("hull", taken.name);
    try testing.expectEqual(@as(usize, 1), meshes.count());
    try testing.expect(meshes.get(hull) == null);
    try testing.expect(!meshes.contains(hull));
    // Removing it again says so rather than pretending.
    try testing.expect(meshes.remove(hull) == null);

    // The other handle did not move.
    try testing.expectEqualStrings("wing", meshes.get(wing).?.name);
}

test "a reused slot does not answer the old handle" {
    var meshes: Table(Mesh) = .empty;
    defer meshes.deinit(testing.allocator);

    const first = try meshes.add(testing.allocator, .{ .name = "first" });
    try testing.expectEqual(@as(u32, 0), first.index);
    try testing.expectEqual(@as(u32, 1), first.generation);

    _ = meshes.remove(first);
    const second = try meshes.add(testing.allocator, .{ .name = "second" });

    // Same slot, next generation - which is exactly the case a bare index
    // would get wrong.
    try testing.expectEqual(first.index, second.index);
    try testing.expectEqual(@as(u32, 2), second.generation);
    try testing.expect(!first.eql(second));
    try testing.expect(meshes.get(first) == null);
    try testing.expectEqualStrings("second", meshes.get(second).?.name);

    // And one slot was enough for both.
    try testing.expectEqual(@as(usize, 1), meshes.slotCount());
}

test "handles survive everything moving around them" {
    var meshes: Table(Mesh) = .empty;
    defer meshes.deinit(testing.allocator);

    var handles: [100]Table(Mesh).Handle = undefined;
    for (&handles, 0..) |*h, i| {
        h.* = try meshes.add(testing.allocator, .{ .name = "mesh", .triangles = @intCast(i) });
    }

    // Take out every other one, then put back twice as many, which reuses the
    // freed slots and grows past them.
    var i: usize = 0;
    while (i < handles.len) : (i += 2) {
        try testing.expectEqual(@as(u32, @intCast(i)), meshes.remove(handles[i]).?.triangles);
    }
    for (0..100) |j| {
        _ = try meshes.add(testing.allocator, .{ .name = "later", .triangles = @intCast(j) });
    }

    // Every handle that was not removed still finds what it was given.
    i = 1;
    while (i < handles.len) : (i += 2) {
        try testing.expectEqual(@as(u32, @intCast(i)), meshes.get(handles[i]).?.triangles);
    }
    // And every handle that was removed still finds nothing.
    i = 0;
    while (i < handles.len) : (i += 2) {
        try testing.expect(meshes.get(handles[i]) == null);
    }
    try testing.expectEqual(@as(usize, 150), meshes.count());
}

test "free slots are reused before the table grows" {
    var meshes: Table(Mesh) = .empty;
    defer meshes.deinit(testing.allocator);

    const a = try meshes.add(testing.allocator, .{ .name = "a" });
    const b = try meshes.add(testing.allocator, .{ .name = "b" });
    const c = try meshes.add(testing.allocator, .{ .name = "c" });
    try testing.expectEqual(@as(usize, 3), meshes.slotCount());

    _ = meshes.remove(a);
    _ = meshes.remove(c);
    try testing.expectEqual(@as(usize, 3), meshes.slotCount());

    // The chain is last freed first, so slot 2 comes back before slot 0.
    try testing.expectEqual(@as(u32, 2), (try meshes.add(testing.allocator, .{ .name = "d" })).index);
    try testing.expectEqual(@as(u32, 0), (try meshes.add(testing.allocator, .{ .name = "e" })).index);
    try testing.expectEqual(@as(usize, 3), meshes.slotCount());

    // Only now is there nothing to reuse.
    try testing.expectEqual(@as(u32, 3), (try meshes.add(testing.allocator, .{ .name = "f" })).index);
    try testing.expect(meshes.contains(b));
}

test "clearing keeps the generations" {
    var meshes: Table(Mesh) = .empty;
    defer meshes.deinit(testing.allocator);

    const a = try meshes.add(testing.allocator, .{ .name = "a" });
    _ = try meshes.add(testing.allocator, .{ .name = "b" });

    meshes.clearRetainingCapacity();
    try testing.expectEqual(@as(usize, 0), meshes.count());
    try testing.expectEqual(@as(usize, 2), meshes.slotCount());
    try testing.expect(meshes.get(a) == null);

    // The slots come back in order, but with their generations moved on, so
    // no handle from before the clear resolves.
    const fresh = try meshes.add(testing.allocator, .{ .name = "fresh" });
    try testing.expectEqual(a.index, fresh.index);
    try testing.expect(!a.eql(fresh));
    try testing.expectEqualStrings("fresh", meshes.get(fresh).?.name);
}

test "iterating hands back handles that work" {
    var meshes: Table(Mesh) = .empty;
    defer meshes.deinit(testing.allocator);

    const a = try meshes.add(testing.allocator, .{ .name = "a" });
    const b = try meshes.add(testing.allocator, .{ .name = "b" });
    const c = try meshes.add(testing.allocator, .{ .name = "c" });
    _ = meshes.remove(b);

    var seen: usize = 0;
    var it = meshes.iterator();
    while (it.next()) |entry| {
        seen += 1;
        // The handle the iterator gives back is the one that was handed out.
        try testing.expect(entry.handle.eql(if (seen == 1) a else c));
        try testing.expectEqual(entry.value, meshes.get(entry.handle).?);
        entry.value.triangles = 9;
    }
    try testing.expectEqual(@as(usize, 2), seen);
    try testing.expectEqual(@as(u32, 9), meshes.get(a).?.triangles);
    try testing.expectEqual(@as(u32, 9), meshes.get(c).?.triangles);
}

test "handles that were never handed out" {
    var meshes: Table(Mesh) = .empty;
    defer meshes.deinit(testing.allocator);

    const real = try meshes.add(testing.allocator, .{ .name = "real" });

    try testing.expect(meshes.get(.none) == null);
    try testing.expect(meshes.get(.{ .index = 99, .generation = 1 }) == null);
    try testing.expect(meshes.get(.{ .index = real.index, .generation = 99 }) == null);
    try testing.expect(meshes.remove(.none) == null);
    try testing.expect(meshes.contains(real));
}

test "generations wrap past zero rather than onto it" {
    var meshes: Table(Mesh) = .empty;
    defer meshes.deinit(testing.allocator);

    var h = try meshes.add(testing.allocator, .{ .name = "a" });
    // Start one removal short of the wrap.
    meshes.slots.items[0].generation = std.math.maxInt(u32);
    h.generation = std.math.maxInt(u32);

    _ = meshes.remove(h);
    const after = try meshes.add(testing.allocator, .{ .name = "b" });
    try testing.expectEqual(@as(u32, 1), after.generation);
    try testing.expect(!after.isNone());
    try testing.expectEqualStrings("b", meshes.get(after).?.name);
}

test "a table of handles into another table" {
    // The shape this is for: entries that refer to each other by handle
    // rather than by pointer, so either table can grow without anything
    // going stale.
    const Instance = struct { mesh: Handle(Mesh), scale: f32 };

    var meshes: Table(Mesh) = .empty;
    defer meshes.deinit(testing.allocator);
    var instances: Table(Instance) = .empty;
    defer instances.deinit(testing.allocator);

    const hull = try meshes.add(testing.allocator, .{ .name = "hull" });
    const one = try instances.add(testing.allocator, .{ .mesh = hull, .scale = 1 });
    const two = try instances.add(testing.allocator, .{ .mesh = hull, .scale = 2 });

    try testing.expectEqualStrings("hull", meshes.get(instances.get(one).?.mesh).?.name);

    // The mesh goes. Both instances still exist, and both now know that what
    // they pointed at does not.
    _ = meshes.remove(hull);
    try testing.expect(meshes.get(instances.get(one).?.mesh) == null);
    try testing.expect(meshes.get(instances.get(two).?.mesh) == null);
    try testing.expectEqual(@as(usize, 2), instances.count());
}
