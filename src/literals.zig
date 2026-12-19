// SPDX-License-Identifier: MIT OR Apache-2.0
// Compiler-only conversion of Zig literals to C-compatible byte values.
const std = @import("std");
pub fn uuid(comptime text: []const u8) [16]u8 {
    return comptime blk: {
        @setEvalBranchQuota(100000);
        var body = text;
        if (body.len >= 9 and std.ascii.eqlIgnoreCase(body[0..9], "urn:uuid:")) body = body[9..];
        if (body.len >= 2 and body[0] == '{' and body[body.len - 1] == '}') body = body[1 .. body.len - 1];
        var hex: [32]u8 = undefined;
        var n: usize = 0;
        for (body) |byte| {
            if (byte == '-') continue;
            if (n == hex.len) @compileError("fluxion-id: UUID literal needs 32 hexadecimal digits");
            hex[n] = byte;
            n += 1;
        }
        if (n != hex.len) @compileError("fluxion-id: UUID literal needs 32 hexadecimal digits");
        var bytes: [16]u8 = undefined;
        _ = std.fmt.hexToBytes(&bytes, &hex) catch @compileError("fluxion-id: invalid UUID literal");
        break :blk bytes;
    };
}
pub fn prefix(comptime text: []const u8) void {
    comptime {
        if (text.len > 63) @compileError("fluxion-id: TypeID prefix is too long");
        if (text.len != 0 and (text[0] == '_' or text[text.len - 1] == '_')) @compileError("fluxion-id: invalid TypeID prefix");
        for (text) |byte| {
            if (!std.ascii.isLower(byte) and byte != '_') @compileError("fluxion-id: invalid TypeID prefix");
        }
    }
}
pub fn typeId(comptime text: []const u8) struct { prefix: [63]u8, len: u8, bytes: [16]u8 } {
    return comptime blk: {
        @setEvalBranchQuota(100000);
        const cut = std.mem.findScalarLast(u8, text, '_');
        const name = if (cut) |at| text[0..at] else "";
        const suffix = if (cut) |at| text[at + 1 ..] else text;
        if (cut == 0) @compileError("fluxion-id: empty TypeID prefix before underscore");
        prefix(name);
        if (suffix.len != 26) @compileError("fluxion-id: TypeID literal needs a 26-digit suffix");
        var digits: [26]u8 = undefined;
        for (suffix, 0..) |byte, i| {
            const n = std.mem.findScalar(u8, "0123456789abcdefghjkmnpqrstvwxyz", byte) orelse @compileError("fluxion-id: invalid TypeID literal");
            digits[i] = "0123456789abcdefghijklmnopqrstuv"[n];
        }
        const value = std.fmt.parseInt(u128, &digits, 32) catch @compileError("fluxion-id: TypeID literal overflows 128 bits");
        var bytes: [16]u8 = undefined;
        std.mem.writeInt(u128, &bytes, value, .big);
        var padded: [63]u8 = @splat(0);
        @memcpy(padded[0..name.len], name);
        break :blk .{ .prefix = padded, .len = name.len, .bytes = bytes };
    };
}
