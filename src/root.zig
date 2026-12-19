// SPDX-License-Identifier: MIT OR Apache-2.0
// Compatibility types and ownership glue for the C implementation.
const std = @import("std");
const literals = @import("literals.zig");
const c = @import("c");
fn check(status: c_int) void {
    if (status != c.FX_ID_OK) @panic("fluxion-id native operation failed");
}
fn randomBytes(context: ?*anyopaque, out: [*c]u8, len: usize) callconv(.c) c_int {
    const rng: *std.Random = @ptrCast(@alignCast(context.?));
    rng.bytes(out[0..len]);
    return 0;
}
fn ordering(value: c_int) std.math.Order {
    return if (value < 0) .lt else if (value > 0) .gt else .eq;
}

pub const Uuid = extern struct {
    bytes: [16]u8,
    pub const nil: Uuid = .{ .bytes = @splat(0) };
    pub const max: Uuid = .{ .bytes = @splat(255) };
    pub const string_len: usize = 36;
    pub const urn_prefix = "urn:uuid:";
    pub const urn_len: usize = 45;
    pub const ParseError = error{ InvalidCharacter, InvalidLength };
    pub const Variant = enum { ncs, rfc9562, microsoft, reserved };
    pub const Case = enum { lower, upper };
    pub const namespaces = struct {
        pub const dns = parseComptime("6ba7b810-9dad-11d1-80b4-00c04fd430c8");
        pub const url = parseComptime("6ba7b811-9dad-11d1-80b4-00c04fd430c8");
        pub const oid = parseComptime("6ba7b812-9dad-11d1-80b4-00c04fd430c8");
        pub const x500 = parseComptime("6ba7b814-9dad-11d1-80b4-00c04fd430c8");
    };
    fn native(self: Uuid) c.fx_id_uuid {
        return .{ .bytes = self.bytes };
    }
    pub fn fromBytes(bytes: [16]u8) Uuid {
        return .{ .bytes = bytes };
    }
    pub fn fromInt(value: u128) Uuid {
        var out: Uuid = undefined;
        std.mem.writeInt(u128, &out.bytes, value, .big);
        return out;
    }
    pub fn toInt(self: Uuid) u128 {
        return std.mem.readInt(u128, &self.bytes, .big);
    }
    pub fn random(rng: std.Random) Uuid {
        var source = rng;
        var out: c.fx_id_uuid = undefined;
        check(c.fx_id_uuid_random(&out, randomBytes, &source));
        return .fromBytes(out.bytes);
    }
    pub fn sortable(rng: std.Random, unix_ms: i64) Uuid {
        var source = rng;
        var out: c.fx_id_uuid = undefined;
        check(c.fx_id_uuid_sortable(&out, randomBytes, &source, unix_ms));
        return .fromBytes(out.bytes);
    }
    pub const Clock = struct {
        last_ms: i64,
        counter: u12,
        pub const init: Clock = .{ .last_ms = std.math.minInt(i64), .counter = 0 };
        pub fn next(self: *Clock, rng: std.Random, unix_ms: i64) Uuid {
            var clock: c.fx_id_clock = .{ .last_ms = self.last_ms, .counter = self.counter, .reserved = 0 };
            var source = rng;
            var out: c.fx_id_uuid = undefined;
            const status = c.fx_id_clock_next(&clock, &out, randomBytes, &source, unix_ms);
            if (status == c.FX_ID_EXHAUSTED) @panic("fluxion-id: UUID clock exhausted");
            check(status);
            self.last_ms = clock.last_ms;
            self.counter = @intCast(clock.counter);
            return .fromBytes(out.bytes);
        }
    };
    pub fn fromName(namespace: Uuid, name: []const u8) Uuid {
        const ns = namespace.native();
        var out: c.fx_id_uuid = undefined;
        check(c.fx_id_uuid_from_name(&out, &ns, name.ptr, name.len));
        return .fromBytes(out.bytes);
    }
    pub fn parse(text: []const u8) ParseError!Uuid {
        var out: c.fx_id_uuid = undefined;
        switch (c.fx_id_uuid_parse(&out, text.ptr, text.len)) {
            c.FX_ID_OK => return .fromBytes(out.bytes),
            c.FX_ID_INVALID_CHARACTER => return error.InvalidCharacter,
            else => return error.InvalidLength,
        }
    }
    pub fn parseComptime(comptime text: []const u8) Uuid {
        return .{ .bytes = comptime literals.uuid(text) };
    }
    pub fn toString(self: Uuid) [string_len]u8 {
        return self.toStringCase(.lower);
    }
    pub fn toStringCase(self: Uuid, case: Case) [string_len]u8 {
        var out: [string_len]u8 = undefined;
        const value = self.native();
        var written: usize = undefined;
        check(c.fx_id_uuid_format(&out, out.len, &value, @intFromBool(case == .upper), 0, &written));
        return out;
    }
    pub fn toUrn(self: Uuid) [urn_len]u8 {
        var out: [urn_len]u8 = undefined;
        const value = self.native();
        var written: usize = undefined;
        check(c.fx_id_uuid_format(&out, out.len, &value, 0, 2, &written));
        return out;
    }
    pub fn format(self: Uuid, w: *std.Io.Writer) std.Io.Writer.Error!void {
        try w.writeAll(&self.toString());
    }
    pub fn version(self: Uuid) u4 {
        const value = self.native();
        return @intCast(c.fx_id_uuid_version(&value));
    }
    pub fn variant(self: Uuid) Variant {
        const value = self.native();
        return @fromBackingInt(@intCast(c.fx_id_uuid_variant(&value)));
    }
    pub fn timestamp(self: Uuid) ?i64 {
        const value = self.native();
        var ms: i64 = undefined;
        return if (c.fx_id_uuid_timestamp(&value, &ms) == c.FX_ID_OK) ms else null;
    }
    pub fn isNil(self: Uuid) bool {
        return self.eql(nil);
    }
    pub fn isMax(self: Uuid) bool {
        return self.eql(max);
    }
    pub fn eql(self: Uuid, other: Uuid) bool {
        return self.order(other) == .eq;
    }
    pub fn order(self: Uuid, other: Uuid) std.math.Order {
        const a = self.native();
        const b = other.native();
        return ordering(c.fx_id_uuid_compare(&a, &b));
    }
    pub fn lessThan(self: Uuid, other: Uuid) bool {
        return self.order(other) == .lt;
    }
    pub fn hash(self: Uuid) u64 {
        const value = self.native();
        return c.fx_id_uuid_hash(&value);
    }
};

pub const TypeId = extern struct {
    prefix_bytes: [63]u8,
    prefix_len: u8,
    uuid: Uuid,
    pub const max_prefix_len: usize = 63;
    pub const suffix_len: usize = 26;
    pub const max_string_len: usize = 90;
    pub const PrefixError = error{ PrefixTooLong, InvalidPrefix };
    pub const ParseError = PrefixError || error{ InvalidSuffix, SuffixOverflow };
    fn native(self: TypeId) c.fx_id_typeid {
        return .{ .prefix_bytes = self.prefix_bytes, .prefix_len = self.prefix_len, .uuid = self.uuid.native() };
    }
    fn fromNative(value: c.fx_id_typeid) TypeId {
        return .{ .prefix_bytes = value.prefix_bytes, .prefix_len = value.prefix_len, .uuid = .fromBytes(value.uuid.bytes) };
    }
    pub fn init(prefix_text: []const u8, uuid: Uuid) PrefixError!TypeId {
        var out: c.fx_id_typeid = undefined;
        const value = uuid.native();
        switch (c.fx_id_typeid_init(&out, prefix_text.ptr, prefix_text.len, &value)) {
            c.FX_ID_OK => return fromNative(out),
            c.FX_ID_PREFIX_TOO_LONG => return error.PrefixTooLong,
            else => return error.InvalidPrefix,
        }
    }
    pub fn parse(text: []const u8) ParseError!TypeId {
        var out: c.fx_id_typeid = undefined;
        switch (c.fx_id_typeid_parse(&out, text.ptr, text.len)) {
            c.FX_ID_OK => return fromNative(out),
            c.FX_ID_PREFIX_TOO_LONG => return error.PrefixTooLong,
            c.FX_ID_INVALID_PREFIX => return error.InvalidPrefix,
            c.FX_ID_SUFFIX_OVERFLOW => return error.SuffixOverflow,
            else => return error.InvalidSuffix,
        }
    }
    pub fn parseComptime(comptime text: []const u8) TypeId {
        const literal = comptime literals.typeId(text);
        return .{ .prefix_bytes = literal.prefix, .prefix_len = literal.len, .uuid = .fromBytes(literal.bytes) };
    }
    pub fn Kind(comptime prefix_text: []const u8) type {
        comptime literals.prefix(prefix_text);
        return struct {
            pub const prefix = prefix_text;
            pub const ParseError = TypeId.ParseError || error{WrongPrefix};
            pub fn of(uuid: Uuid) TypeId {
                return TypeId.init(prefix_text, uuid) catch unreachable;
            }
            pub fn sortable(rng: std.Random, unix_ms: i64) TypeId {
                return of(Uuid.sortable(rng, unix_ms));
            }
            pub fn parse(text: []const u8) @This().ParseError!TypeId {
                // The C's own parse against a known prefix, which checks it once.
                var out: c.fx_id_typeid = undefined;
                switch (c.fx_id_typeid_parse_kind(&out, text.ptr, text.len, prefix_text.ptr, prefix_text.len)) {
                    c.FX_ID_OK => return fromNative(out),
                    c.FX_ID_PREFIX_TOO_LONG => return error.PrefixTooLong,
                    c.FX_ID_INVALID_PREFIX => return error.InvalidPrefix,
                    c.FX_ID_SUFFIX_OVERFLOW => return error.SuffixOverflow,
                    c.FX_ID_WRONG_PREFIX => return error.WrongPrefix,
                    else => return error.InvalidSuffix,
                }
            }
            pub fn matches(value: TypeId) bool {
                return value.hasPrefix(prefix_text);
            }
        };
    }
    pub fn prefix(self: *const TypeId) []const u8 {
        return self.prefix_bytes[0..self.prefix_len];
    }
    pub fn hasPrefix(self: *const TypeId, text: []const u8) bool {
        const value = self.native();
        return c.fx_id_typeid_has_prefix(&value, text.ptr, text.len) != 0;
    }
    pub fn suffix(self: TypeId) [suffix_len]u8 {
        const value = self.uuid.native();
        var out: [suffix_len]u8 = undefined;
        check(c.fx_id_base32_encode(&out, out.len, &value));
        return out;
    }
    pub fn stringLen(self: TypeId) usize {
        return if (self.prefix_len == 0) suffix_len else self.prefix_len + 1 + suffix_len;
    }
    pub fn toString(self: *const TypeId, buf: *[max_string_len]u8) []u8 {
        const value = self.native();
        var n: usize = undefined;
        check(c.fx_id_typeid_format(buf, buf.len, &value, &n));
        return buf[0..n];
    }
    pub fn format(self: TypeId, w: *std.Io.Writer) std.Io.Writer.Error!void {
        var buf: [max_string_len]u8 = undefined;
        try w.writeAll(self.toString(&buf));
    }
    pub fn timestamp(self: TypeId) ?i64 {
        return self.uuid.timestamp();
    }
    pub fn eql(self: TypeId, other: TypeId) bool {
        return self.order(other) == .eq;
    }
    pub fn order(self: TypeId, other: TypeId) std.math.Order {
        const a = self.native();
        const b = other.native();
        return ordering(c.fx_id_typeid_compare(&a, &b));
    }
    pub fn lessThan(self: TypeId, other: TypeId) bool {
        return self.order(other) == .lt;
    }
    pub fn hash(self: *const TypeId) u64 {
        const value = self.native();
        return c.fx_id_typeid_hash(&value);
    }
};

pub const handle = struct {
    pub fn Handle(comptime T: type) type {
        return packed struct(u64) {
            index: u32,
            generation: u32,
            const Self = @This();
            pub const Target = T;
            pub const none: Self = .{ .index = 0, .generation = 0 };
            pub fn isNone(self: Self) bool {
                return self.generation == 0;
            }
            pub fn eql(self: Self, other: Self) bool {
                return self.toInt() == other.toInt();
            }
            pub fn toInt(self: Self) u64 {
                return @bitCast(self);
            }
            pub fn fromInt(value: u64) Self {
                return @bitCast(value);
            }
            pub fn format(self: Self, w: *std.Io.Writer) std.Io.Writer.Error!void {
                var out: [22]u8 = undefined;
                var n: usize = undefined;
                check(c.fx_id_handle_format(&out, out.len, self.toInt(), &n));
                try w.writeAll(out[0..n]);
            }
        };
    }
    pub fn Table(comptime T: type) type {
        const H = handle.Handle(T);
        return struct {
            const Self = @This();
            pub const Handle = H;
            const end = std.math.maxInt(u32);
            const Slot = struct { generation: u32, next_free: u32, occupied: u32, value: ?T };
            slots: std.ArrayList(Slot) = .empty,
            first_free: u32 = end,
            live: usize = 0,
            pub const empty: Self = .{};
            fn native(self: *const Self) c.fx_id_table {
                return .{ .slots = self.slots.items.ptr, .capacity = @min(self.slots.capacity, end), .count = self.slots.items.len, .stride = @sizeOf(Slot), .generation_offset = @offsetOf(Slot, "generation"), .next_offset = @offsetOf(Slot, "next_free"), .occupied_offset = @offsetOf(Slot, "occupied"), .live = self.live, .first_free = self.first_free };
            }
            fn sync(self: *Self, view: c.fx_id_table) void {
                self.slots.items.len = view.count;
                self.first_free = view.first_free;
                self.live = view.live;
            }
            pub fn deinit(self: *Self, gpa: std.mem.Allocator) void {
                self.slots.deinit(gpa);
                self.* = undefined;
            }
            pub fn add(self: *Self, gpa: std.mem.Allocator, value: T) std.mem.Allocator.Error!H {
                if (self.first_free == end) {
                    if (self.slots.items.len >= end) return error.OutOfMemory;
                    try self.slots.ensureUnusedCapacity(gpa, 1);
                }
                // The table is well formed however it is used (see contains).
                var view = self.native();
                var result: u64 = undefined;
                check(c.fx_id_table_add_unchecked(&view, &result));
                self.sync(view);
                const h = H.fromInt(result);
                self.slots.items[h.index].value = value;
                return h;
            }
            pub fn remove(self: *Self, h: H) ?T {
                const value = (self.get(h) orelse return null).*;
                var view = self.native();
                check(c.fx_id_table_remove_unchecked(&view, h.toInt()));
                self.sync(view);
                self.slots.items[h.index].value = null;
                return value;
            }
            pub fn clearRetainingCapacity(self: *Self) void {
                var view = self.native();
                check(c.fx_id_table_clear(&view));
                self.sync(view);
                for (self.slots.items) |*slot| slot.value = null;
            }
            pub fn get(self: *Self, h: H) ?*T {
                if (!self.contains(h)) return null;
                return &self.slots.items[h.index].value.?;
            }
            pub fn getConst(self: *const Self, h: H) ?*const T {
                if (!self.contains(h)) return null;
                return &self.slots.items[h.index].value.?;
            }
            pub fn contains(self: *const Self, h: H) bool {
                // The table is well formed however it is used: the C's own
                // lookup, inline, without checking it again each time.
                const view = self.native();
                return c.fx_id_table_contains_unchecked(&view, h.toInt()) != 0;
            }
            pub fn count(self: *const Self) usize {
                return self.live;
            }
            pub fn slotCount(self: *const Self) usize {
                return self.slots.items.len;
            }
            pub fn iterator(self: *Self) Iterator {
                return .{ .table = self };
            }
            pub const Iterator = struct {
                table: *Self,
                index: u32 = 0,
                pub const Entry = struct { handle: H, value: *T };
                pub fn next(self: *Iterator) ?Entry {
                    const view = self.table.native();
                    var cursor: usize = self.index;
                    var result: u64 = undefined;
                    const status = c.fx_id_table_next_unchecked(&view, &cursor, &result);
                    if (status == c.FX_ID_NOT_FOUND) return null;
                    check(status);
                    self.index = @intCast(cursor);
                    const h = H.fromInt(result);
                    return .{ .handle = h, .value = &self.table.slots.items[h.index].value.? };
                }
            };
        };
    }
};
pub const Handle = handle.Handle;
pub const Table = handle.Table;
pub const Kind = TypeId.Kind;
pub fn random(rng: std.Random) Uuid {
    return .random(rng);
}
pub fn sortable(rng: std.Random, unix_ms: i64) Uuid {
    return .sortable(rng, unix_ms);
}
pub fn parse(text: []const u8) Uuid.ParseError!Uuid {
    return .parse(text);
}
pub fn unixMillis(io: std.Io) i64 {
    return std.Io.Clock.real.now(io).toMilliseconds();
}
