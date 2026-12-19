// SPDX-License-Identifier: MIT OR Apache-2.0

//! Minting, reading, writing and resolving ids, timed, from a fixed seed.
//!
//!   zig build bench                          timings, printed
//!   zig build bench -- --out id.json         and written as fluxion-bench-v1
//!   zig build bench -- --only handle         only the cases whose name has "handle"
//!   zig build bench -- --rounds 15           more rounds (default 9, --quick 5)
//!
//! Each operation is a batch of 1024 or 4096, as an asset import or a level
//! load does them: uuids minted three ways, parsed and printed, type ids
//! printed and parsed, and a handle table filled, looked up at random,
//! churned and walked.

const std = @import("std");
const builtin = @import("builtin");
const ids = @import("fluxion_id");

const Allocator = std.mem.Allocator;
const Io = std.Io;

const lib_name = "id";

const batch = 1024;
const table_size = 4096;
/// A fixed clock: what is timed is the minting, not reading the time.
const fixed_unix_ms: i64 = 1_767_225_600_000;

/// The namespace an asset pipeline names its files in.
const project = ids.Uuid.parseComptime("2f8a1c40-6d3e-4b17-9f22-c1a5e7b90d34");

const Mesh = struct { triangles: u32, material: u32, bounds: [6]f32 };

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const gpa = init.gpa;
    var bench = try Bench.fromArgs(init, lib_name);

    var prng = std.Random.DefaultPrng.init(0x5eed_1d00);
    const random = prng.random();

    // ------------------------------------------------------------- uuids
    const Minting = struct { prng: std.Random.DefaultPrng, clock: ids.Uuid.Clock };
    var minting: Minting = .{ .prng = .init(0x5eed_1d01), .clock = .init };
    try bench.run("uuid-random-v4-x1024", .{ .items = batch }, &minting, struct {
        fn operation(state: *Minting) void {
            const rng = state.prng.random();
            for (0..batch) |_| std.mem.doNotOptimizeAway(ids.random(rng));
        }
    }.operation);
    try bench.run("uuid-clock-next-v7-x1024", .{ .items = batch }, &minting, struct {
        fn operation(state: *Minting) void {
            const rng = state.prng.random();
            for (0..batch) |_| std.mem.doNotOptimizeAway(state.clock.next(rng, fixed_unix_ms));
        }
    }.operation);

    // Asset paths, as an import names what it reads.
    const paths = try arena.alloc([]const u8, batch);
    var path_bytes: u64 = 0;
    for (paths, 0..) |*path, index| {
        const folders = [_][]const u8{ "models", "textures", "sounds", "levels/forest", "ui/icons" };
        const extensions = [_][]const u8{ ".glb", ".png", ".ogg", ".level", ".svg" };
        path.* = try std.fmt.allocPrint(arena, "{s}/asset_{x:0>8}_{d}{s}", .{
            folders[random.uintLessThan(usize, folders.len)], random.int(u32), index, extensions[random.uintLessThan(usize, extensions.len)],
        });
        path_bytes += path.len;
    }
    try bench.run("uuid-from-name-v5-x1024", .{ .items = batch, .bytes = path_bytes }, paths, struct {
        fn operation(names: []const []const u8) void {
            for (names) |name| std.mem.doNotOptimizeAway(ids.Uuid.fromName(project, name));
        }
    }.operation);

    const uuids = try arena.alloc(ids.Uuid, table_size);
    for (uuids) |*uuid| uuid.* = ids.sortable(random, fixed_unix_ms + random.intRangeAtMost(i64, 0, 86_400_000));
    const uuid_texts = try arena.alloc([ids.Uuid.string_len]u8, batch);
    for (uuid_texts, uuids[0..batch]) |*text, uuid| text.* = uuid.toString();
    try bench.run("uuid-to-string-x1024", .{ .items = batch }, uuids[0..batch], struct {
        fn operation(values: []const ids.Uuid) void {
            for (values) |uuid| std.mem.doNotOptimizeAway(uuid.toString());
        }
    }.operation);
    try bench.run("uuid-parse-x1024", .{ .items = batch, .bytes = batch * ids.Uuid.string_len }, uuid_texts, struct {
        fn operation(texts: []const [ids.Uuid.string_len]u8) !void {
            for (texts) |*text| std.mem.doNotOptimizeAway(try ids.parse(text));
        }
    }.operation);
    try bench.run("uuid-hash-x4096", .{ .items = table_size }, uuids, struct {
        fn operation(values: []const ids.Uuid) void {
            for (values) |uuid| std.mem.doNotOptimizeAway(uuid.hash());
        }
    }.operation);
    // Sorting a copy: what a save file or an index does before it writes.
    const SortInput = struct { source: []const ids.Uuid, scratch: []ids.Uuid };
    try bench.run("uuid-sort-x4096", .{ .items = table_size }, SortInput{ .source = uuids, .scratch = try arena.alloc(ids.Uuid, table_size) }, struct {
        fn operation(input: SortInput) void {
            @memcpy(input.scratch, input.source);
            std.mem.sort(ids.Uuid, input.scratch, {}, struct {
                fn lessThan(_: void, left: ids.Uuid, right: ids.Uuid) bool {
                    return left.lessThan(right);
                }
            }.lessThan);
            std.mem.doNotOptimizeAway(input.scratch[0]);
        }
    }.operation);

    // ------------------------------------------------------------- type ids
    const MeshKind = ids.Kind("mesh");
    const type_ids = try arena.alloc(ids.TypeId, batch);
    for (type_ids, uuids[0..batch]) |*type_id, uuid| type_id.* = MeshKind.of(uuid);
    const type_id_texts = try arena.alloc([]const u8, batch);
    var type_id_bytes: u64 = 0;
    for (type_id_texts, type_ids) |*text, type_id| {
        var buffer: [ids.TypeId.max_string_len]u8 = undefined;
        text.* = try arena.dupe(u8, type_id.toString(&buffer));
        type_id_bytes += text.len;
    }
    try bench.run("typeid-to-string-x1024", .{ .items = batch }, type_ids, struct {
        fn operation(values: []const ids.TypeId) void {
            var buffer: [ids.TypeId.max_string_len]u8 = undefined;
            for (values) |*type_id| std.mem.doNotOptimizeAway(type_id.toString(&buffer).len);
        }
    }.operation);
    try bench.run("typeid-parse-kind-x1024", .{ .items = batch, .bytes = type_id_bytes }, type_id_texts, struct {
        fn operation(texts: []const []const u8) !void {
            for (texts) |text| std.mem.doNotOptimizeAway(try MeshKind.parse(text));
        }
    }.operation);

    // ------------------------------------------------------------- handles
    const MeshTable = ids.Table(Mesh);
    const Tables = struct {
        gpa: Allocator,
        table: MeshTable,
        handles: []MeshTable.Handle,
        lookup_order: []const u32,
        prng: std.Random.DefaultPrng,
    };
    var tables: Tables = .{
        .gpa = gpa,
        .table = .empty,
        .handles = try arena.alloc(MeshTable.Handle, table_size),
        .lookup_order = undefined,
        .prng = .init(0x5eed_1d02),
    };
    defer tables.table.deinit(gpa);
    const lookup_order = try arena.alloc(u32, table_size);
    for (lookup_order) |*slot| slot.* = random.uintLessThan(u32, table_size);
    tables.lookup_order = lookup_order;

    // Filling an emptied table: its slots are kept, so this is the steady
    // state of a level reloaded, not the first allocation.
    try bench.run("handle-table-add-x4096", .{ .items = table_size }, &tables, struct {
        fn operation(state: *Tables) !void {
            state.table.clearRetainingCapacity();
            for (state.handles, 0..) |*slot, index| slot.* = try state.table.add(state.gpa, meshFor(index));
        }
    }.operation);
    try bench.run("handle-table-get-random-x4096", .{ .items = table_size }, &tables, struct {
        fn operation(state: *Tables) void {
            var triangles: u64 = 0;
            for (state.lookup_order) |slot| triangles += state.table.get(state.handles[slot]).?.triangles;
            std.mem.doNotOptimizeAway(triangles);
        }
    }.operation);
    // A quarter of the entries removed and replaced, at random: units dying
    // and spawning.
    try bench.run("handle-table-churn-remove-add-x1024", .{ .items = table_size / 4 }, &tables, struct {
        fn operation(state: *Tables) !void {
            const rng = state.prng.random();
            for (0..table_size / 4) |_| {
                const slot = rng.uintLessThan(usize, table_size);
                const removed = state.table.remove(state.handles[slot]).?;
                state.handles[slot] = try state.table.add(state.gpa, removed);
            }
        }
    }.operation);
    try bench.run("handle-table-iterate-x4096", .{ .items = table_size }, &tables, struct {
        fn operation(state: *Tables) void {
            var triangles: u64 = 0;
            var iterator = state.table.iterator();
            while (iterator.next()) |entry| triangles += entry.value.triangles;
            std.mem.doNotOptimizeAway(triangles);
        }
    }.operation);
    // Stale handles: what a dangling reference costs to find out.
    const stale = try arena.alloc(MeshTable.Handle, table_size);
    for (stale, tables.handles) |*dead, live| dead.* = .{ .index = live.index, .generation = live.generation -% 1 };
    const StaleInput = struct { table: *MeshTable, handles: []const MeshTable.Handle };
    try bench.run("handle-table-get-stale-x4096", .{ .items = table_size }, StaleInput{ .table = &tables.table, .handles = stale }, struct {
        fn operation(input: StaleInput) void {
            var misses: u64 = 0;
            for (input.handles) |dead| misses += @intFromBool(input.table.get(dead) == null);
            std.mem.doNotOptimizeAway(misses);
        }
    }.operation);

    try bench.finish();
}

fn meshFor(index: usize) Mesh {
    const value: u32 = @truncate(index);
    return .{ .triangles = value *% 37 +% 12, .material = value % 17, .bounds = @splat(@floatFromInt(value)) };
}

// -------------------------------------------------------------------------
// The timing harness: the same in every Fluxion library's bench.
// -------------------------------------------------------------------------

/// How much one operation does, for the throughput figures.
const Work = struct {
    /// Bytes read or written per operation; gives GB/s when non-zero.
    bytes: u64 = 0,
    /// Things done per operation (keys hashed, vectors transformed); gives
    /// ns per item and items a second when more than one.
    items: u64 = 1,
    /// Further figures of the case's own, written into `extra` as they are.
    extra: []const Extra = &.{},
};

const Extra = struct { key: []const u8, value: f64 };

const Result = struct {
    case: []const u8,
    ns_median: f64,
    ns_p95: f64,
    iters: u64,
    work: Work,
};

const Bench = struct {
    lib: []const u8,
    gpa: Allocator,
    arena: Allocator,
    io: Io,
    rounds: usize,
    only: ?[]const u8,
    out_path: ?[]const u8,
    stdout: Io.File.Writer,
    stdout_buffer: [4096]u8,
    results: std.ArrayList(Result),

    const max_rounds = 64;
    const round_target_ns: u64 = 30 * std.time.ns_per_ms;

    fn fromArgs(init: std.process.Init, lib: []const u8) !*Bench {
        const arena = init.arena.allocator();
        const args = try init.minimal.args.toSlice(arena);
        const bench = try arena.create(Bench);
        bench.* = .{
            .lib = lib,
            .gpa = init.gpa,
            .arena = arena,
            .io = init.io,
            .rounds = 9,
            .only = null,
            .out_path = null,
            .stdout = undefined,
            .stdout_buffer = undefined,
            .results = .empty,
        };
        bench.stdout = .init(.stdout(), init.io, &bench.stdout_buffer);
        var index: usize = 1;
        while (index < args.len) : (index += 1) {
            const argument = args[index];
            const value = if (index + 1 < args.len) args[index + 1] else "";
            if (std.mem.eql(u8, argument, "--out")) {
                bench.out_path = value;
                index += 1;
            } else if (std.mem.eql(u8, argument, "--only")) {
                bench.only = value;
                index += 1;
            } else if (std.mem.eql(u8, argument, "--rounds")) {
                bench.rounds = std.math.clamp(try std.fmt.parseInt(usize, value, 10), 1, max_rounds);
                index += 1;
            } else if (std.mem.eql(u8, argument, "--quick")) {
                bench.rounds = 5;
            } else {
                std.debug.print("unknown argument: {s}\n", .{argument});
                return error.BadArgument;
            }
        }
        try bench.writer().print("{s:<44}{s:>12}{s:>12}{s:>9}{s:>12}\n", .{ "case", "median", "p95", "spread", "throughput" });
        return bench;
    }

    fn writer(bench: *Bench) *Io.Writer {
        return &bench.stdout.interface;
    }

    fn nanosSince(bench: *Bench, start: Io.Timestamp) u64 {
        const elapsed = start.durationTo(Io.Timestamp.now(bench.io, .awake));
        return @intCast(@max(elapsed.nanoseconds, 0));
    }

    /// Times `operation(context)`: each round repeats it until the round
    /// takes at least 30 ms, and the result is the time of one operation.
    fn run(bench: *Bench, name: []const u8, work: Work, context: anytype, comptime operation: anytype) !void {
        if (bench.only) |filter| if (std.mem.indexOf(u8, name, filter) == null) return;

        // Warm up, then double the repetitions until a batch is long enough
        // to time, and scale that up to a round.
        var repetitions: u64 = 1;
        while (true) {
            const start = Io.Timestamp.now(bench.io, .awake);
            for (0..repetitions) |_| try call(operation, context);
            const elapsed = bench.nanosSince(start);
            if (elapsed >= round_target_ns / 16) {
                repetitions = @max(1, (repetitions * round_target_ns + elapsed - 1) / elapsed);
                break;
            }
            repetitions *= 2;
        }

        var samples: [max_rounds]f64 = undefined;
        for (samples[0..bench.rounds]) |*sample| {
            const start = Io.Timestamp.now(bench.io, .awake);
            for (0..repetitions) |_| try call(operation, context);
            sample.* = @as(f64, @floatFromInt(bench.nanosSince(start))) / @as(f64, @floatFromInt(repetitions));
        }
        const sorted = samples[0..bench.rounds];
        std.mem.sort(f64, sorted, {}, std.sort.asc(f64));
        const p95_index = @min(sorted.len - 1, (sorted.len * 95 + 99) / 100 - 1);
        // A floor of a picosecond keeps the rates finite.
        const result: Result = .{
            .case = name,
            .ns_median = @max(sorted[sorted.len / 2], 1e-3),
            .ns_p95 = @max(sorted[p95_index], 1e-3),
            .iters = repetitions * bench.rounds,
            .work = work,
        };
        try bench.results.append(bench.arena, result);
        try bench.print(result);
    }

    /// Adds figures measured after the fact (how fragmented a heap ended up)
    /// to the case just run; nothing when `--only` skipped it.
    fn annotateLast(bench: *Bench, name: []const u8, extra: []const Extra) !void {
        if (bench.results.items.len == 0) return;
        const last = &bench.results.items[bench.results.items.len - 1];
        if (!std.mem.eql(u8, last.case, name)) return;
        const joined = try bench.arena.alloc(Extra, last.work.extra.len + extra.len);
        @memcpy(joined[0..last.work.extra.len], last.work.extra);
        @memcpy(joined[last.work.extra.len..], extra);
        last.work.extra = joined;
        for (extra) |figure| try bench.writer().print("{s:<44}{s} = {d:.4}\n", .{ "", figure.key, figure.value });
        try bench.writer().flush();
    }

    fn call(comptime operation: anytype, context: anytype) !void {
        const ReturnType = @typeInfo(@TypeOf(operation)).@"fn".return_type.?;
        if (@typeInfo(ReturnType) == .error_union) {
            try operation(context);
        } else {
            operation(context);
        }
    }

    fn print(bench: *Bench, result: Result) !void {
        const out = bench.writer();
        try out.print("{s:<44}{d:>9.3} us{d:>9.3} us{d:>8.1}%", .{
            result.case, result.ns_median / 1e3, result.ns_p95 / 1e3, spreadPercent(result),
        });
        if (result.work.bytes > 0) {
            try out.print("{d:>8.2} GB/s", .{gigabytesPerSecond(result)});
        } else if (result.work.items > 1) {
            try out.print("{d:>8.2} ns/item", .{result.ns_median / @as(f64, @floatFromInt(result.work.items))});
        } else {
            try out.print("{d:>8.2} Mop/s", .{1e3 / result.ns_median});
        }
        try out.writeAll("\n");
        try out.flush();
    }

    fn spreadPercent(result: Result) f64 {
        return if (result.ns_median > 0) 100 * (result.ns_p95 - result.ns_median) / result.ns_median else 0;
    }

    fn gigabytesPerSecond(result: Result) f64 {
        return @as(f64, @floatFromInt(result.work.bytes)) / result.ns_median;
    }

    fn finish(bench: *Bench) !void {
        defer bench.writer().flush() catch {};
        const path = bench.out_path orelse return;
        var json: Io.Writer.Allocating = .init(bench.gpa);
        defer json.deinit();
        const w = &json.writer;
        try w.print("{{\"schema\": \"fluxion-bench-v1\", \"lib\": \"{s}\", \"machine\": {{\"cpu\": \"{s}\", \"arch\": \"{s}\", \"os\": \"{s}\"}}, \"optimize\": \"{s}\", \"rounds\": {d},\n \"results\": [\n", .{
            bench.lib, builtin.cpu.model.name, @tagName(builtin.cpu.arch), @tagName(builtin.os.tag), @tagName(builtin.mode), bench.rounds,
        });
        for (bench.results.items, 0..) |result, index| {
            const items: f64 = @floatFromInt(result.work.items);
            try w.print("  {{\"lib\": \"{s}\", \"case\": \"{s}\", \"better\": \"lower\", \"ns_median\": {d}, \"ns_p95\": {d}, \"bytes\": {d}, \"iters\": {d}, \"extra\": {{\"spread_pct\": {d:.2}, \"ns_per_op\": {d:.3}, \"ops_per_s\": {d:.1}", .{
                bench.lib,                                         result.case,
                @as(u64, @intFromFloat(@round(result.ns_median))), @as(u64, @intFromFloat(@round(result.ns_p95))),
                result.work.bytes,                                 result.iters,
                spreadPercent(result),                             result.ns_median,
                1e9 / result.ns_median,
            });
            if (result.work.bytes > 0) try w.print(", \"gb_per_s\": {d:.3}", .{gigabytesPerSecond(result)});
            if (result.work.items > 1) try w.print(", \"items\": {d}, \"ns_per_item\": {d:.3}, \"items_per_s\": {d:.1}", .{
                result.work.items, result.ns_median / items, 1e9 * items / result.ns_median,
            });
            for (result.work.extra) |extra| try w.print(", \"{s}\": {d:.4}", .{ extra.key, extra.value });
            try w.print("}}}}{s}\n", .{if (index + 1 < bench.results.items.len) "," else ""});
        }
        try w.writeAll(" ]}\n");
        try Io.Dir.cwd().writeFile(bench.io, .{ .sub_path = path, .data = json.written() });
        try bench.writer().print("wrote {s}\n", .{path});
    }
};
