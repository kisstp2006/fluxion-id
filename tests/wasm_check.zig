// SPDX-License-Identifier: MIT OR Apache-2.0
//! What `zig build test` builds for wasm32-freestanding and never runs: the
//! library as a browser build has it, with no C library under it, so that a
//! call into the C that has nothing to link against there fails the suite.
const std = @import("std");
const ids = @import("fluxion_id");

var buffer: [4096]u8 = undefined;

export fn check(seed: u64, len: usize) u64 {
    var prng: std.Random.DefaultPrng = .init(seed);
    const uuid = ids.Uuid.random(prng.random());
    const text = uuid.toString();
    const back = ids.Uuid.parse(text[0..@min(len, text.len)]) catch return 0;
    const type_id = ids.TypeId.init("user", back) catch return 1;
    var out: [ids.TypeId.max_string_len]u8 = undefined;
    const said = type_id.toString(&out);
    var fixed: std.heap.FixedBufferAllocator = .init(&buffer);
    const gpa = fixed.allocator();
    var table: ids.Table(u32) = .empty;
    defer table.deinit(gpa);
    const h = table.add(gpa, @intCast(said.len)) catch return 2;
    const held = table.contains(h);
    _ = table.remove(h);
    return back.hash() ^ type_id.hash() ^ @intFromBool(held) ^ ids.Uuid.fromName(uuid, said).hash();
}
