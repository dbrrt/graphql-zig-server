const std = @import("std");
const bolt = @import("bolt");
const http = @import("http.zig");

const default_address = "127.0.0.1";
const default_port: u16 = 8090;

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);

    var address: []const u8 = default_address;
    var port: u16 = default_port;

    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const arg = args[i];
        if (std.mem.eql(u8, arg, "--address")) {
            i += 1;
            if (i >= args.len) return error.MissingAddress;
            address = args[i];
        } else if (std.mem.eql(u8, arg, "--port")) {
            i += 1;
            if (i >= args.len) return error.MissingPort;
            port = std.fmt.parseInt(u16, args[i], 10) catch return error.BadPort;
        } else if (std.mem.eql(u8, arg, "--help")) {
            std.log.info("usage: graphql-server [--address {s}] [--port {d}]", .{ default_address, default_port });
            return;
        } else {
            std.log.err("unknown argument: {s}", .{arg});
            return error.BadArgument;
        }
    }

    var server = bolt.Server.init(address, port, &http.handle, .{});
    std.log.info("graphql on http://{s}:{d}/graphql", .{ address, port });
    try server.run();
}
