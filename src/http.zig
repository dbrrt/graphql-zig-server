const std = @import("std");
const bolt = @import("bolt");
const gql = @import("graphql.zig");
const reply = @import("reply.zig");
const schema = @import("schema.zig");

const content_type = "application/graphql-response+json; charset=utf-8";

/// Serves `served` on GET and POST /graphql until the process stops.
pub fn serve(comptime served: *const gql.Schema, address: []const u8, port: u16) !void {
    var server = bolt.Server.init(address, port, &Endpoint(served).handle, .{});
    try server.run();
}

/// Serves the included schema on GET and POST /graphql until the process stops.
pub fn listen(address: []const u8, port: u16) !void {
    return serve(&schema.schema, address, port);
}

/// Answers one request with the included schema.
pub fn handle(req: *const bolt.Request, resp: *bolt.Response) void {
    respond(&schema.schema, req, resp);
}

/// Bolt takes a plain function pointer, so the schema is bound at compile time.
fn Endpoint(comptime served: *const gql.Schema) type {
    return struct {
        fn handle(req: *const bolt.Request, resp: *bolt.Response) void {
            respond(served, req, resp);
        }
    };
}

fn respond(served: *const gql.Schema, req: *const bolt.Request, resp: *bolt.Response) void {
    if (!std.mem.eql(u8, req.path(), "/graphql")) {
        resp.status = 404;
        resp.setHeader("content-type", "text/plain; charset=utf-8") catch {};
        resp.body = "not found\n";
        return;
    }
    if (req.method != .GET and req.method != .POST) {
        resp.status = 405;
        resp.setHeader("allow", "GET, POST") catch {};
        finish(resp, 405, "{\"errors\":[{\"message\":\"method not allowed\"}]}");
        return;
    }

    var arena_state = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    const incoming = readRequest(arena, req) catch {
        finish(resp, 500, reply.oom);
        return;
    };
    switch (incoming) {
        .reject => |rej| {
            const slot = reply.take();
            if (!gql.writeErrors(slot, rej.message, false)) {
                finish(resp, 500, reply.oom);
                return;
            }
            finish(resp, rej.status, slot.slice());
        },
        .ok => |doc| {
            const outcome = gql.execute(arena, served, doc.source, doc.operation_name, doc.variables);
            const slot = reply.take();
            const wrote = switch (outcome) {
                .data => |value| gql.writeData(slot, value),
                .request_error => |msg| gql.writeErrors(slot, msg, false),
                .exec_error => |msg| gql.writeErrors(slot, msg, true),
                .oom => false,
            };
            if (outcome == .oom or !wrote) {
                finish(resp, 500, reply.oom);
                return;
            }
            const status: u16 = switch (outcome) {
                .data, .exec_error => 200,
                .request_error => 400,
                .oom => 500,
            };
            finish(resp, status, slot.slice());
        },
    }
}

const Incoming = struct {
    source: []const u8,
    operation_name: ?[]const u8,
    variables: ?std.json.Value,
};

const Read = union(enum) {
    ok: Incoming,
    reject: struct { status: u16, message: []const u8 },
};

fn readRequest(arena: std.mem.Allocator, req: *const bolt.Request) error{OutOfMemory}!Read {
    if (req.method == .GET) return readGet(arena, req);
    const typed = req.header("content-type") orelse {
        return .{ .reject = .{ .status = 415, .message = "POST body must be application/json." } };
    };
    if (!isJson(typed)) {
        return .{ .reject = .{ .status = 415, .message = "POST body must be application/json." } };
    }
    const body = std.json.parseFromSliceLeaky(std.json.Value, arena, req.body, .{}) catch {
        return .{ .reject = .{ .status = 400, .message = "request body is not JSON." } };
    };
    if (body != .object) return .{ .reject = .{ .status = 400, .message = "JSON body must be an object." } };
    const query = body.object.get("query") orelse {
        return .{ .reject = .{ .status = 400, .message = "The query is missing." } };
    };
    if (query != .string) return .{ .reject = .{ .status = 400, .message = "query must be a string." } };

    var operation_name: ?[]const u8 = null;
    if (body.object.get("operationName")) |name| {
        switch (name) {
            .null => {},
            .string => |text| {
                if (text.len == 0) return .{ .reject = .{ .status = 400, .message = "operationName must not be empty." } };
                operation_name = text;
            },
            else => return .{ .reject = .{ .status = 400, .message = "operationName must be a string or null." } },
        }
    }

    var variables: ?std.json.Value = null;
    if (body.object.get("variables")) |vars| {
        switch (vars) {
            .null => {},
            .object => variables = vars,
            else => return .{ .reject = .{ .status = 400, .message = "variables must be an object or null." } },
        }
    }

    return .{ .ok = .{
        .source = query.string,
        .operation_name = operation_name,
        .variables = variables,
    } };
}

fn readGet(arena: std.mem.Allocator, req: *const bolt.Request) error{OutOfMemory}!Read {
    const raw = req.query() orelse return .{ .reject = .{ .status = 400, .message = "The query is missing." } };
    const query_raw = param(raw, "query") orelse return .{ .reject = .{ .status = 400, .message = "The query is missing." } };
    const source = percentDecode(arena, query_raw) catch {
        return .{ .reject = .{ .status = 400, .message = "query string is not URL-encoded." } };
    };
    if (source.len == 0) return .{ .reject = .{ .status = 400, .message = "The query is missing." } };

    var operation_name: ?[]const u8 = null;
    if (param(raw, "operationName")) |encoded| {
        const name = percentDecode(arena, encoded) catch {
            return .{ .reject = .{ .status = 400, .message = "query string is not URL-encoded." } };
        };
        if (name.len == 0) return .{ .reject = .{ .status = 400, .message = "operationName must not be empty." } };
        operation_name = name;
    }

    var variables: ?std.json.Value = null;
    if (param(raw, "variables")) |encoded| {
        const text = percentDecode(arena, encoded) catch {
            return .{ .reject = .{ .status = 400, .message = "query string is not URL-encoded." } };
        };
        const parsed = std.json.parseFromSliceLeaky(std.json.Value, arena, text, .{}) catch {
            return .{ .reject = .{ .status = 400, .message = "variables must be a JSON object." } };
        };
        switch (parsed) {
            .null => {},
            .object => variables = parsed,
            else => return .{ .reject = .{ .status = 400, .message = "variables must be an object or null." } },
        }
    }

    return .{ .ok = .{
        .source = source,
        .operation_name = operation_name,
        .variables = variables,
    } };
}

fn finish(resp: *bolt.Response, status: u16, body: []const u8) void {
    resp.status = status;
    resp.setHeader("content-type", content_type) catch {};
    resp.body = body;
}

fn isJson(header: []const u8) bool {
    const trimmed = std.mem.trim(u8, header, " \t");
    const semi = std.mem.indexOfScalar(u8, trimmed, ';') orelse trimmed.len;
    const media = std.mem.trim(u8, trimmed[0..semi], " \t");
    return std.ascii.eqlIgnoreCase(media, "application/json");
}

fn param(query: []const u8, name: []const u8) ?[]const u8 {
    var it = std.mem.splitScalar(u8, query, '&');
    while (it.next()) |pair| {
        const eq = std.mem.indexOfScalar(u8, pair, '=') orelse {
            if (std.mem.eql(u8, pair, name)) return "";
            continue;
        };
        if (std.mem.eql(u8, pair[0..eq], name)) return pair[eq + 1 ..];
    }
    return null;
}

fn percentDecode(arena: std.mem.Allocator, src: []const u8) error{ BadEncoding, OutOfMemory }![]u8 {
    const out = try arena.alloc(u8, src.len);
    var n: usize = 0;
    var i: usize = 0;
    while (i < src.len) : (i += 1) {
        if (src[i] == '+') {
            out[n] = ' ';
            n += 1;
            continue;
        }
        if (src[i] == '%') {
            if (i + 2 >= src.len) return error.BadEncoding;
            const hex = std.fmt.parseInt(u8, src[i + 1 .. i + 3], 16) catch return error.BadEncoding;
            out[n] = hex;
            n += 1;
            i += 2;
            continue;
        }
        out[n] = src[i];
        n += 1;
    }
    return out[0..n];
}

fn call(method: bolt.Method, target: []const u8, headers: []const bolt.Header, body: []const u8) bolt.Response {
    return callWith(&handle, method, target, headers, body);
}

fn callWith(
    handler: bolt.Handler,
    method: bolt.Method,
    target: []const u8,
    headers: []const bolt.Header,
    body: []const u8,
) bolt.Response {
    var scratch: [64]u8 = undefined;
    var resp: bolt.Response = undefined;
    resp.reset(&scratch);
    const req = bolt.Request{
        .method = method,
        .target = target,
        .version = .http_1_1,
        .headers = headers,
        .body = body,
        .keep_alive = true,
    };
    handler(&req, &resp);
    return resp;
}

fn headerValue(resp: *const bolt.Response, name: []const u8) ?[]const u8 {
    for (resp.headers_buf[0..resp.headers_len]) |item| {
        if (std.ascii.eqlIgnoreCase(item.name, name)) return item.value;
    }
    return null;
}

test "POST executes a query" {
    const headers = [_]bolt.Header{
        .{ .name = "content-type", .value = "application/json; charset=utf-8" },
    };
    const resp = call(.POST, "/graphql", &headers, "{\"query\":\"{ books { title } }\"}");
    try std.testing.expectEqual(@as(u16, 200), resp.status);
    try std.testing.expect(std.mem.startsWith(
        u8,
        resp.body,
        "{\"data\":{\"books\":[{\"title\":\"The Left Hand of Darkness\"},{\"title\":\"Kindred\"},{\"title\":\"The Dispossessed\"}",
    ));
    try std.testing.expect(std.mem.endsWith(u8, resp.body, "]}}"));
}

fn testGreeting(ctx: *gql.Ctx) gql.ResolverError!gql.Value {
    _ = ctx;
    return .{ .string = "from the app" };
}

const test_schema: gql.Schema = .{
    .query = "Query",
    .types = &.{
        .{ .name = "Query", .fields = &.{.{ .name = "greeting", .resolve = testGreeting }} },
    },
};

test "an endpoint serves the schema it was given" {
    const headers = [_]bolt.Header{
        .{ .name = "content-type", .value = "application/json" },
    };
    const own = callWith(&Endpoint(&test_schema).handle, .POST, "/graphql", &headers, "{\"query\":\"{ greeting }\"}");
    try std.testing.expectEqual(@as(u16, 200), own.status);
    try std.testing.expectEqualStrings("{\"data\":{\"greeting\":\"from the app\"}}", own.body);

    const included = callWith(&Endpoint(&test_schema).handle, .POST, "/graphql", &headers, "{\"query\":\"{ hello }\"}");
    try std.testing.expectEqual(@as(u16, 400), included.status);
    try std.testing.expectEqualStrings(
        "{\"errors\":[{\"message\":\"Cannot query field \\\"hello\\\" on type \\\"Query\\\".\"}]}",
        included.body,
    );
}

test "POST executes a mutation and a subscription" {
    const headers = [_]bolt.Header{
        .{ .name = "content-type", .value = "application/json" },
    };
    const created = call(
        .POST,
        "/graphql",
        &headers,
        "{\"query\":\"mutation { addBook(title: \\\"Dune\\\", author: \\\"Frank Herbert\\\") { title author } }\"}",
    );
    try std.testing.expectEqual(@as(u16, 200), created.status);
    try std.testing.expectEqualStrings(
        "{\"data\":{\"addBook\":{\"title\":\"Dune\",\"author\":\"Frank Herbert\"}}}",
        created.body,
    );

    const event = call(
        .POST,
        "/graphql",
        &headers,
        "{\"query\":\"subscription { book(id: \\\"2\\\") { title } }\"}",
    );
    try std.testing.expectEqual(@as(u16, 200), event.status);
    try std.testing.expectEqualStrings("{\"data\":{\"book\":{\"title\":\"Kindred\"}}}", event.body);

    const two = call(
        .POST,
        "/graphql",
        &headers,
        "{\"query\":\"subscription { a: book(id: \\\"2\\\") { title } b: book(id: \\\"1\\\") { title } }\"}",
    );
    try std.testing.expectEqual(@as(u16, 400), two.status);
    try std.testing.expectEqualStrings(
        "{\"errors\":[{\"message\":\"A subscription must have exactly one root field.\"}]}",
        two.body,
    );
}

test "POST accepts a response larger than 256 KiB" {
    const headers = [_]bolt.Header{
        .{ .name = "content-type", .value = "application/json" },
    };
    const title_len = 256 * 1024 + 64;
    const prefix = "{\"query\":\"mutation { addBook(title: \\\"";
    const suffix = "\\\", author: \\\"Ada\\\") { title } }\"}";
    const body = try std.testing.allocator.alloc(u8, prefix.len + title_len + suffix.len);
    defer std.testing.allocator.free(body);
    @memcpy(body[0..prefix.len], prefix);
    @memset(body[prefix.len..][0..title_len], 'a');
    @memcpy(body[prefix.len + title_len ..], suffix);

    const resp = call(.POST, "/graphql", &headers, body);
    try std.testing.expectEqual(@as(u16, 200), resp.status);
    try std.testing.expect(resp.body.len > 256 * 1024);
    try std.testing.expect(std.mem.indexOf(u8, resp.body, "\"title\":\"") != null);
}

test "GET decodes the query string" {
    const resp = call(.GET, "/graphql?query=%7Bhello%7D", &.{}, "");
    try std.testing.expectEqual(@as(u16, 200), resp.status);
    try std.testing.expectEqualStrings(content_type, headerValue(&resp, "content-type").?);
    try std.testing.expectEqualStrings("{\"data\":{\"hello\":\"Hello from bolt\"}}", resp.body);
}

test "POST passes variables and an operation name" {
    const headers = [_]bolt.Header{
        .{ .name = "content-type", .value = "application/json" },
    };
    const body =
        \\{"query":"query Book($id: ID!) { book(id: $id) { title author } }","operationName":"Book","variables":{"id":"2"}}
    ;
    const resp = call(.POST, "/graphql", &headers, body);
    try std.testing.expectEqual(@as(u16, 200), resp.status);
    try std.testing.expectEqualStrings(
        "{\"data\":{\"book\":{\"title\":\"Kindred\",\"author\":\"Octavia E. Butler\"}}}",
        resp.body,
    );
}

test "reject a disallowed method, a bad body, and a bad query escape" {
    const denied = call(.PUT, "/graphql", &.{}, "");
    try std.testing.expectEqual(@as(u16, 405), denied.status);
    try std.testing.expectEqualStrings("GET, POST", headerValue(&denied, "allow").?);
    try std.testing.expectEqualStrings("{\"errors\":[{\"message\":\"method not allowed\"}]}", denied.body);

    const headers = [_]bolt.Header{
        .{ .name = "content-type", .value = "application/json" },
    };
    const bad = call(.POST, "/graphql", &headers, "{");
    try std.testing.expectEqual(@as(u16, 400), bad.status);
    try std.testing.expectEqualStrings("{\"errors\":[{\"message\":\"request body is not JSON.\"}]}", bad.body);

    const escaped = call(.GET, "/graphql?query=%ZZ", &.{}, "");
    try std.testing.expectEqual(@as(u16, 400), escaped.status);
    try std.testing.expectEqualStrings("{\"errors\":[{\"message\":\"query string is not URL-encoded.\"}]}", escaped.body);
}

test "reject a missing query, a bad media type, and an unknown path" {
    const headers = [_]bolt.Header{
        .{ .name = "content-type", .value = "text/plain" },
    };
    const media = call(.POST, "/graphql", &headers, "{\"query\":\"{ hello }\"}");
    try std.testing.expectEqual(@as(u16, 415), media.status);

    const json_headers = [_]bolt.Header{
        .{ .name = "content-type", .value = "application/json" },
    };
    const missing = call(.POST, "/graphql", &json_headers, "{}");
    try std.testing.expectEqual(@as(u16, 400), missing.status);
    try std.testing.expectEqualStrings("{\"errors\":[{\"message\":\"The query is missing.\"}]}", missing.body);

    const bad_field = call(.POST, "/graphql", &json_headers, "{\"query\":\"{ nope }\"}");
    try std.testing.expectEqual(@as(u16, 400), bad_field.status);
    try std.testing.expectEqualStrings(
        "{\"errors\":[{\"message\":\"Cannot query field \\\"nope\\\" on type \\\"Query\\\".\"}]}",
        bad_field.body,
    );

    const other = call(.GET, "/health", &.{}, "");
    try std.testing.expectEqual(@as(u16, 404), other.status);
    try std.testing.expectEqualStrings("not found\n", other.body);
}
