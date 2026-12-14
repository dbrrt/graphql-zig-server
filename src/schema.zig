const std = @import("std");
const gql = @import("graphql.zig");

/// The served schema. Add a field by extending `Query` and, for a nested
/// object, adding a `TypeDef` whose name matches `FieldDef.of`.
pub const schema: gql.Schema = .{
    .query = "Query",
    .types = &.{
        .{
            .name = "Query",
            .fields = &.{
                .{ .name = "hello", .kind = .scalar, .resolve = hello },
                .{ .name = "book", .kind = .object, .of = "Book", .resolve = book },
                .{ .name = "books", .kind = .list_object, .of = "Book", .resolve = books },
            },
        },
        .{
            .name = "Book",
            .fields = &.{
                .{ .name = "id", .kind = .scalar },
                .{ .name = "title", .kind = .scalar },
                .{ .name = "author", .kind = .scalar },
            },
        },
    },
};

const Book = struct {
    id: []const u8,
    title: []const u8,
    author: []const u8,
};

const catalog = [_]Book{
    .{ .id = "1", .title = "The Left Hand of Darkness", .author = "Ursula K. Le Guin" },
    .{ .id = "2", .title = "Kindred", .author = "Octavia E. Butler" },
    .{ .id = "3", .title = "The Dispossessed", .author = "Ursula K. Le Guin" },
};

pub fn execute(
    arena: std.mem.Allocator,
    source: []const u8,
    operation_name: ?[]const u8,
    variables: ?std.json.Value,
) gql.Outcome {
    return gql.execute(arena, &schema, source, operation_name, variables);
}

fn hello(ctx: *gql.Ctx) gql.ResolverError!gql.Value {
    _ = ctx;
    return .{ .string = "Hello from bolt" };
}

fn book(ctx: *gql.Ctx) gql.ResolverError!gql.Value {
    const id = try idText(ctx);
    for (catalog) |item| {
        if (std.mem.eql(u8, item.id, id)) return try bookValue(ctx, item);
    }
    return .null;
}

fn books(ctx: *gql.Ctx) gql.ResolverError!gql.Value {
    const items = try ctx.arena.alloc(gql.Value, catalog.len);
    for (catalog, 0..) |item, i| items[i] = try bookValue(ctx, item);
    return .{ .list = items };
}

fn bookValue(ctx: *gql.Ctx, item: Book) gql.ResolverError!gql.Value {
    const fields = try ctx.arena.alloc(gql.Field, 3);
    fields[0] = .{ .name = "id", .value = .{ .string = item.id } };
    fields[1] = .{ .name = "title", .value = .{ .string = item.title } };
    fields[2] = .{ .name = "author", .value = .{ .string = item.author } };
    return .{ .object = fields };
}

fn idText(ctx: *gql.Ctx) gql.ResolverError![]const u8 {
    const value = ctx.arg("id") orelse return ctx.request("Field \"book\" argument \"id\" of type \"ID!\" is required.");
    return switch (value) {
        .string => |text| text,
        .int => |n| std.fmt.allocPrint(ctx.arena, "{d}", .{n}) catch return error.OutOfMemory,
        else => ctx.request("Field \"book\" argument \"id\" must be a string or an integer."),
    };
}

test "hello and a selected book title" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    const hi = execute(arena, "{ hello }", null, null);
    try std.testing.expectEqualStrings("Hello from bolt", hi.data.get("hello").?.string);

    const one = execute(arena, "{ book(id: \"2\") { title author } }", null, null);
    const found = one.data.get("book").?.object;
    try std.testing.expectEqualStrings("title", found[0].name);
    try std.testing.expectEqualStrings("Kindred", found[0].value.string);
    try std.testing.expectEqualStrings("Octavia E. Butler", found[1].value.string);

    const missing = execute(arena, "{ book(id: \"9\") { title } }", null, null);
    try std.testing.expect(missing.data.get("book").? == .null);
}

test "variable lookup and an unknown field" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    const vars = try std.json.parseFromSliceLeaky(std.json.Value, arena, "{\"id\":\"1\"}", .{});
    const doc = execute(arena, "query Book($id: ID!) { book(id: $id) { title } }", "Book", vars);
    try std.testing.expectEqualStrings("The Left Hand of Darkness", doc.data.get("book").?.get("title").?.string);

    const bad = execute(arena, "{ nope }", null, null);
    try std.testing.expectEqualStrings("Cannot query field \"nope\" on type \"Query\".", bad.request_error);

    const by_int = execute(arena, "{ book(id: 1) { title } }", null, null);
    try std.testing.expectEqualStrings("The Left Hand of Darkness", by_int.data.get("book").?.get("title").?.string);
}

test "a mutation is refused" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const bad = execute(arena_state.allocator(), "mutation { hello }", null, null);
    try std.testing.expectEqualStrings("This server does not serve mutations.", bad.request_error);
}
