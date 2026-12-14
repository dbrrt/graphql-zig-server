const std = @import("std");

/// Bolt copies `resp.body` into the connection write buffer when the bytes fit.
/// A body that does not fit is kept by pointer until the socket accepts it, which
/// can be after the handler returns and after later requests on the same thread.
/// Each response is written into a thread-local slot. A slot is reused only after
/// `ring_len` later responses on that thread.
const ring_len = 128;
const max_len = 256 * 1024;

pub const Slot = struct {
    bytes: []u8 = &.{},
    len: usize = 0,

    pub fn slice(self: *const Slot) []const u8 {
        return self.bytes[0..self.len];
    }

    pub fn reset(self: *Slot) void {
        self.len = 0;
    }

    pub fn append(self: *Slot, data: []const u8) bool {
        if (!self.reserve(data.len)) return false;
        @memcpy(self.bytes[self.len..][0..data.len], data);
        self.len += data.len;
        return true;
    }

    pub fn appendByte(self: *Slot, byte: u8) bool {
        if (!self.reserve(1)) return false;
        self.bytes[self.len] = byte;
        self.len += 1;
        return true;
    }

    pub fn appendFmt(self: *Slot, comptime fmt: []const u8, args: anytype) bool {
        var tmp: [128]u8 = undefined;
        const printed = std.fmt.bufPrint(&tmp, fmt, args) catch return false;
        return self.append(printed);
    }

    fn reserve(self: *Slot, extra: usize) bool {
        const need = std.math.add(usize, self.len, extra) catch return false;
        if (need > max_len) return false;
        if (need <= self.bytes.len) return true;
        var cap: usize = if (self.bytes.len == 0) 1024 else self.bytes.len;
        while (cap < need) {
            cap = std.math.mul(usize, cap, 2) catch return false;
            if (cap > max_len) {
                cap = max_len;
                break;
            }
        }
        if (cap < need) return false;
        const gpa = std.heap.smp_allocator;
        const grown = if (self.bytes.len == 0)
            gpa.alloc(u8, cap) catch return false
        else
            gpa.realloc(self.bytes, cap) catch return false;
        self.bytes = grown;
        return true;
    }
};

threadlocal var ring: [ring_len]Slot = [_]Slot{.{}} ** ring_len;
threadlocal var next_slot: usize = 0;

pub fn take() *Slot {
    const slot = &ring[next_slot];
    next_slot = (next_slot + 1) % ring_len;
    slot.reset();
    return slot;
}

pub const too_large = "{\"errors\":[{\"message\":\"response is too large\"}]}";
pub const oom = "{\"errors\":[{\"message\":\"out of memory\"}]}";

test "a reply slot keeps bytes and stops at the size limit" {
    const slot = take();
    try std.testing.expect(slot.append("{\"data\":"));
    try std.testing.expect(slot.appendByte('"'));
    try std.testing.expect(slot.appendFmt("{s}", .{"ok"}));
    try std.testing.expect(slot.append("\"}"));
    try std.testing.expectEqualStrings("{\"data\":\"ok\"}", slot.slice());

    const big = try std.testing.allocator.alloc(u8, max_len);
    defer std.testing.allocator.free(big);
    @memset(big, 'x');
    try std.testing.expect(!slot.append(big));
    try std.testing.expectEqualStrings("{\"data\":\"ok\"}", slot.slice());
}
