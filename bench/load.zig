const std = @import("std");
const posix = std.posix;

/// One in-flight POST per connection. Latency is recorded in 1 µs buckets
/// through 1 ms, then coarser buckets. The reported percentile is the top
/// of the bucket that contains it.
const fine_buckets = 1000;
const mid_buckets = 90;
const coarse_buckets = 90;
const bucket_count = fine_buckets + mid_buckets + coarse_buckets + 1;

const Query = struct {
    name: []const u8,
    body: []const u8,
    needle: []const u8,
};

const queries = [_]Query{
    .{
        .name = "hello",
        .body = "{\"query\":\"{ hello }\"}",
        .needle = "Hello from bolt",
    },
    .{
        .name = "book",
        .body = "{\"query\":\"{ book(id: \\\"2\\\") { title author } }\"}",
        .needle = "Kindred",
    },
    .{
        .name = "books",
        .body = "{\"query\":\"{ books { id title author } }\"}",
        .needle = "The Dispossessed",
    },
};

const Worker = struct {
    port: u16,
    request: []const u8,
    needle: []const u8,
    warmup_ns: u64,
    duration_ns: u64,
    buckets: [bucket_count]u64 = .{0} ** bucket_count,
    ok: u64 = 0,
    err: u64 = 0,
};

const ReadResult = enum { ok, bad, transport };

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);

    var name: []const u8 = "server";
    var query_name: []const u8 = "hello";
    var port: u16 = 8090;
    var connections: usize = 128;
    var warmup_s: u64 = 2;
    var duration_s: u64 = 5;

    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const arg = args[i];
        if (std.mem.eql(u8, arg, "--name")) {
            name = try take(args, &i);
        } else if (std.mem.eql(u8, arg, "--query")) {
            query_name = try take(args, &i);
        } else if (std.mem.eql(u8, arg, "--port")) {
            port = std.fmt.parseInt(u16, try take(args, &i), 10) catch return error.BadPort;
        } else if (std.mem.eql(u8, arg, "--connections")) {
            connections = std.fmt.parseInt(usize, try take(args, &i), 10) catch return error.BadConnections;
        } else if (std.mem.eql(u8, arg, "--warmup")) {
            warmup_s = std.fmt.parseInt(u64, try take(args, &i), 10) catch return error.BadWarmup;
        } else if (std.mem.eql(u8, arg, "--duration")) {
            duration_s = std.fmt.parseInt(u64, try take(args, &i), 10) catch return error.BadDuration;
        } else {
            std.log.err("unknown argument: {s}", .{arg});
            return error.BadArgument;
        }
    }
    if (connections == 0 or connections > 4096) return error.BadConnections;
    if (duration_s == 0) return error.BadDuration;

    const query = for (queries) |q| {
        if (std.mem.eql(u8, q.name, query_name)) break q;
    } else return error.BadQuery;

    const request = try std.fmt.allocPrint(
        arena,
        "POST /graphql HTTP/1.1\r\nHost: 127.0.0.1:{d}\r\nContent-Type: application/json\r\nContent-Length: {d}\r\nConnection: keep-alive\r\n\r\n{s}",
        .{ port, query.body.len, query.body },
    );

    const workers = try arena.alloc(Worker, connections);
    for (workers) |*worker| {
        worker.* = .{
            .port = port,
            .request = request,
            .needle = query.needle,
            .warmup_ns = warmup_s * std.time.ns_per_s,
            .duration_ns = duration_s * std.time.ns_per_s,
        };
    }

    ignoreSigpipe();
    const threads = try arena.alloc(std.Thread, connections);
    for (threads, workers) |*thread, *worker| {
        thread.* = try std.Thread.spawn(.{}, runWorker, .{worker});
    }
    for (threads) |thread| thread.join();

    var buckets: [bucket_count]u64 = .{0} ** bucket_count;
    var ok: u64 = 0;
    var err_count: u64 = 0;
    for (workers) |worker| {
        ok += worker.ok;
        err_count += worker.err;
        for (&buckets, &worker.buckets) |*total, count| total.* += count;
    }

    const rps = ok / duration_s;
    const p50 = percentileUs(&buckets, ok, 50);
    const p99 = percentileUs(&buckets, ok, 99);
    try writeRow(name, query.name, rps, p50, p99, err_count);
    if (ok == 0 or err_count * 10 > ok) std.process.exit(1);
}

fn writeRow(name: []const u8, query: []const u8, rps: u64, p50: u64, p99: u64, err_count: u64) !void {
    var buf: [512]u8 = undefined;
    const line = try std.fmt.bufPrint(&buf, "{s}\t{s}\t{d}\t{d}\t{d}\t{d}\n", .{
        name, query, rps, p50, p99, err_count,
    });
    var off: usize = 0;
    while (off < line.len) {
        const n = posix.system.write(posix.STDOUT_FILENO, line[off..].ptr, line.len - off);
        switch (posix.errno(n)) {
            .SUCCESS => {
                if (n == 0) return error.BrokenPipe;
                off += @intCast(n);
            },
            .INTR => continue,
            else => return error.BrokenPipe,
        }
    }
}

fn take(args: []const []const u8, i: *usize) ![]const u8 {
    i.* += 1;
    if (i.* >= args.len) return error.MissingValue;
    return args[i.*];
}

fn runWorker(worker: *Worker) void {
    const start = mono();
    const measure_at = start + worker.warmup_ns;
    const stop_at = measure_at + worker.duration_ns;

    var fd: posix.fd_t = -1;
    defer {
        if (fd >= 0) _ = posix.system.close(fd);
    }

    var buf: [8192]u8 = undefined;
    var filled: usize = 0;

    while (mono() < stop_at) {
        if (fd < 0) {
            fd = connectTo(worker.port) orelse {
                pauseMs();
                if (mono() >= measure_at) worker.err += 1;
                continue;
            };
            filled = 0;
        }

        const measuring = mono() >= measure_at;
        const t0 = mono();
        if (!writeAll(fd, worker.request)) {
            _ = posix.system.close(fd);
            fd = -1;
            if (measuring) worker.err += 1;
            continue;
        }
        switch (readOne(fd, &buf, &filled, worker.needle)) {
            .transport => {
                _ = posix.system.close(fd);
                fd = -1;
                if (measuring) worker.err += 1;
            },
            .bad => {
                if (measuring) worker.err += 1;
            },
            .ok => if (measuring) {
                const dt = mono() - t0;
                worker.buckets[bucketIndex(dt)] += 1;
                worker.ok += 1;
            },
        }
    }
}

fn connectTo(port: u16) ?posix.fd_t {
    const rc = posix.system.socket(posix.AF.INET, posix.SOCK.STREAM, 0);
    if (posix.errno(rc) != .SUCCESS) return null;
    const fd: posix.fd_t = @intCast(rc);
    var addr = posix.sockaddr.in{
        .port = std.mem.nativeToBig(u16, port),
        .addr = @bitCast([4]u8{ 127, 0, 0, 1 }),
    };
    const connected = posix.system.connect(fd, @ptrCast(&addr), @sizeOf(posix.sockaddr.in));
    if (posix.errno(connected) != .SUCCESS) {
        _ = posix.system.close(fd);
        return null;
    }
    const one: c_int = 1;
    posix.setsockopt(fd, posix.IPPROTO.TCP, posix.TCP.NODELAY, std.mem.asBytes(&one)) catch {};
    if (@hasDecl(posix.SO, "NOSIGPIPE")) {
        posix.setsockopt(fd, posix.SOL.SOCKET, posix.SO.NOSIGPIPE, std.mem.asBytes(&one)) catch {};
    }
    return fd;
}

fn writeAll(fd: posix.fd_t, bytes: []const u8) bool {
    var off: usize = 0;
    while (off < bytes.len) {
        const n = posix.system.write(fd, bytes[off..].ptr, bytes.len - off);
        switch (posix.errno(n)) {
            .SUCCESS => {
                if (n == 0) return false;
                off += @intCast(n);
            },
            .INTR, .AGAIN => continue,
            else => return false,
        }
    }
    return true;
}

fn readOne(fd: posix.fd_t, buf: []u8, filled: *usize, needle: []const u8) ReadResult {
    while (responseEnd(buf[0..filled.*]) == null) {
        if (filled.* == buf.len) return .transport;
        const n = posix.system.read(fd, buf[filled.*..].ptr, buf.len - filled.*);
        switch (posix.errno(n)) {
            .SUCCESS => {
                if (n == 0) return .transport;
                filled.* += @intCast(n);
            },
            .INTR, .AGAIN => continue,
            else => return .transport,
        }
    }
    const end = responseEnd(buf[0..filled.*]).?;
    const good = isSuccess(buf[0..end], needle);
    const rest = filled.* - end;
    if (rest > 0) std.mem.copyForwards(u8, buf[0..rest], buf[end..][0..rest]);
    filled.* = rest;
    return if (good) .ok else .bad;
}

fn responseEnd(buf: []const u8) ?usize {
    const sep = std.mem.indexOf(u8, buf, "\r\n\r\n") orelse return null;
    const len = contentLength(buf[0..sep]) orelse return null;
    const total = sep + 4 + len;
    if (buf.len < total) return null;
    return total;
}

fn contentLength(head: []const u8) ?usize {
    var rest = head;
    while (rest.len > 0) {
        const nl = std.mem.indexOfScalar(u8, rest, '\n') orelse rest.len;
        const line = std.mem.trimEnd(u8, rest[0..nl], "\r");
        const prefix = "content-length:";
        if (line.len >= prefix.len and std.ascii.eqlIgnoreCase(line[0..prefix.len], prefix)) {
            const num = std.mem.trim(u8, line[prefix.len..], " \t");
            return std.fmt.parseInt(usize, num, 10) catch null;
        }
        if (nl == rest.len) break;
        rest = rest[nl + 1 ..];
    }
    return null;
}

fn isSuccess(msg: []const u8, needle: []const u8) bool {
    const sp = std.mem.indexOfScalar(u8, msg, ' ') orelse return false;
    if (sp + 4 >= msg.len) return false;
    if (!std.mem.eql(u8, msg[sp + 1 .. sp + 4], "200")) return false;
    const after = msg[sp + 4];
    if (after != ' ' and after != '\r') return false;
    const sep = std.mem.indexOf(u8, msg, "\r\n\r\n") orelse return false;
    const body = msg[sep + 4 ..];
    if (std.mem.indexOf(u8, body, "\"errors\"")) |_| return false;
    return std.mem.indexOf(u8, body, needle) != null;
}

fn bucketIndex(ns: u64) usize {
    const us = ns / std.time.ns_per_us;
    if (us < fine_buckets) return @intCast(us);
    if (us < 10_000) return fine_buckets + @as(usize, @intCast((us - 1000) / 100));
    if (us < 100_000) return fine_buckets + mid_buckets + @as(usize, @intCast((us - 10_000) / 1000));
    return bucket_count - 1;
}

fn bucketUpperUs(index: usize) u64 {
    if (index < fine_buckets) return @as(u64, index) + 1;
    if (index < fine_buckets + mid_buckets) return 1000 + @as(u64, index - (fine_buckets - 1)) * 100;
    if (index < bucket_count - 1) return 10_000 + @as(u64, index - (fine_buckets + mid_buckets - 1)) * 1000;
    return 100_000;
}

fn percentileUs(buckets: *const [bucket_count]u64, total: u64, percent: u64) u64 {
    if (total == 0) return 0;
    const target = (total * percent + 99) / 100;
    var acc: u64 = 0;
    for (buckets, 0..) |count, index| {
        acc += count;
        if (acc >= target) return bucketUpperUs(index);
    }
    return bucketUpperUs(bucket_count - 1);
}

fn mono() u64 {
    var ts: posix.timespec = undefined;
    if (posix.errno(posix.system.clock_gettime(.MONOTONIC, &ts)) != .SUCCESS) return 0;
    return @as(u64, @intCast(ts.sec)) * std.time.ns_per_s + @as(u64, @intCast(ts.nsec));
}

fn pauseMs() void {
    var req = posix.timespec{ .sec = 0, .nsec = std.time.ns_per_ms };
    while (true) {
        switch (posix.errno(posix.system.nanosleep(&req, &req))) {
            .INTR => continue,
            else => return,
        }
    }
}

fn ignoreSigpipe() void {
    if (!@hasDecl(posix.SIG, "PIPE")) return;
    const act: posix.Sigaction = .{
        .handler = .{ .handler = posix.SIG.IGN },
        .mask = posix.sigemptyset(),
        .flags = 0,
    };
    posix.sigaction(posix.SIG.PIPE, &act, null);
}

test "one content-length response is split from the next byte" {
    const msg = "HTTP/1.1 200 OK\r\nContent-Length: 11\r\n\r\nHello bolt!\n";
    const end = responseEnd(msg).?;
    try std.testing.expectEqual(msg.len - 1, end);
    try std.testing.expect(isSuccess(msg[0..end], "Hello"));
    try std.testing.expect(!isSuccess(msg[0..end], "Kindred"));

    const bad = "HTTP/1.1 200 OK\r\ncontent-length: 12\r\n\r\n{\"errors\":[]}";
    try std.testing.expect(!isSuccess(bad, "errors"));
}

test "latency buckets cover the first millisecond in one-microsecond steps" {
    try std.testing.expectEqual(@as(usize, 0), bucketIndex(0));
    try std.testing.expectEqual(@as(usize, 999), bucketIndex(999 * std.time.ns_per_us));
    try std.testing.expectEqual(@as(u64, 1), bucketUpperUs(0));
    try std.testing.expectEqual(@as(u64, 1000), bucketUpperUs(999));
    try std.testing.expectEqual(@as(usize, 1000), bucketIndex(1000 * std.time.ns_per_us));
    try std.testing.expectEqual(@as(u64, 1100), bucketUpperUs(1000));
}
