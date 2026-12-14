const std = @import("std");
const gql = @import("graphql.zig");

/// The served schema. Add a field by extending `Query` and, for a nested
/// object, adding a `TypeDef` whose name matches `FieldDef.of`.
pub const schema: gql.Schema = .{
    .query = "Query",
    .mutation = "Mutation",
    .subscription = "Subscription",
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
            .name = "Mutation",
            .fields = &.{
                .{ .name = "addBook", .kind = .object, .of = "Book", .resolve = addBook },
            },
        },
        .{
            .name = "Subscription",
            .fields = &.{
                .{ .name = "book", .kind = .object, .of = "Book", .resolve = book },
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

const added_max = 32;

/// Books created by `addBook`. Strings are copied onto `smp_allocator` and kept for the process.
var added = struct {
    mu: std.atomic.Mutex = .unlocked,
    books: [added_max]Book = undefined,
    len: usize = 0,
    next_id: u32 = 4,
}{};

fn lockAdded() void {
    while (!added.mu.tryLock()) std.atomic.spinLoopHint();
}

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
    const item = findBook(id) orelse return .null;
    return bookValue(ctx, item);
}

fn books(ctx: *gql.Ctx) gql.ResolverError!gql.Value {
    var extra: [added_max]Book = undefined;
    lockAdded();
    const extra_len = added.len;
    @memcpy(extra[0..extra_len], added.books[0..extra_len]);
    added.mu.unlock();

    const items = try ctx.arena.alloc(gql.Value, catalog.len + extra_len);
    for (catalog, 0..) |item, i| items[i] = try bookValue(ctx, item);
    for (extra[0..extra_len], 0..) |item, i| items[catalog.len + i] = try bookValue(ctx, item);
    return .{ .list = items };
}

fn addBook(ctx: *gql.Ctx) gql.ResolverError!gql.Value {
    const title = try textArg(ctx, "title", "Field \"addBook\" argument \"title\" of type \"String!\" is required.", "Field \"addBook\" argument \"title\" must be a string.");
    const author = try textArg(ctx, "author", "Field \"addBook\" argument \"author\" of type \"String!\" is required.", "Field \"addBook\" argument \"author\" must be a string.");
    const item = remember(title, author) catch |err| switch (err) {
        error.Full => return ctx.request("The catalog is full."),
        error.OutOfMemory => return error.OutOfMemory,
    };
    return bookValue(ctx, item);
}

const RememberError = error{ Full, OutOfMemory };

fn remember(title: []const u8, author: []const u8) RememberError!Book {
    lockAdded();
    defer added.mu.unlock();
    if (added.len == added.books.len) return error.Full;
    const id = try std.fmt.allocPrint(std.heap.smp_allocator, "{d}", .{added.next_id});
    errdefer std.heap.smp_allocator.free(id);
    const title_copy = try std.heap.smp_allocator.dupe(u8, title);
    errdefer std.heap.smp_allocator.free(title_copy);
    const author_copy = try std.heap.smp_allocator.dupe(u8, author);
    const item = Book{ .id = id, .title = title_copy, .author = author_copy };
    added.books[added.len] = item;
    added.len += 1;
    added.next_id += 1;
    return item;
}

fn findBook(id: []const u8) ?Book {
    for (catalog) |item| {
        if (std.mem.eql(u8, item.id, id)) return item;
    }
    lockAdded();
    defer added.mu.unlock();
    for (added.books[0..added.len]) |item| {
        if (std.mem.eql(u8, item.id, id)) return item;
    }
    return null;
}

fn bookValue(ctx: *gql.Ctx, item: Book) gql.ResolverError!gql.Value {
    const fields = try ctx.arena.alloc(gql.Field, 3);
    fields[0] = .{ .name = "id", .value = .{ .string = item.id } };
    fields[1] = .{ .name = "title", .value = .{ .string = item.title } };
    fields[2] = .{ .name = "author", .value = .{ .string = item.author } };
    return .{ .object = fields };
}

fn textArg(ctx: *gql.Ctx, name: []const u8, missing: []const u8, bad: []const u8) gql.ResolverError![]const u8 {
    const value = ctx.arg(name) orelse return ctx.request(missing);
    return switch (value) {
        .string => |text| text,
        else => ctx.request(bad),
    };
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

test "an alias, __typename, and a duplicated field" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    const named = execute(arena, "{ hi: hello __typename }", null, null);
    try std.testing.expectEqualStrings("Hello from bolt", named.data.get("hi").?.string);
    try std.testing.expectEqualStrings("Query", named.data.get("__typename").?.string);
    try std.testing.expect(named.data.get("hello") == null);

    const dup = execute(arena, "{ hello hello }", null, null);
    try std.testing.expectEqualStrings("Field \"hello\" is duplicated.", dup.request_error);

    const other = execute(arena, "query Book { hello }", "Other", null);
    try std.testing.expectEqualStrings("The operation name does not match the document.", other.request_error);
}

test "addBook stores a book that a query and a subscription can read" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    const created = execute(arena, "mutation { addBook(title: \"Dune\", author: \"Frank Herbert\") { id title author } }", null, null);
    const book_obj = created.data.get("addBook").?;
    const id = book_obj.get("id").?.string;
    try std.testing.expectEqualStrings("Dune", book_obj.get("title").?.string);
    try std.testing.expectEqualStrings("Frank Herbert", book_obj.get("author").?.string);

    const query = try std.fmt.allocPrint(arena, "{{ book(id: \"{s}\") {{ title }} }}", .{id});
    const found = execute(arena, query, null, null);
    try std.testing.expectEqualStrings("Dune", found.data.get("book").?.get("title").?.string);

    const listed = execute(arena, "{ books { id } }", null, null);
    var saw = false;
    for (listed.data.get("books").?.list) |item| {
        if (std.mem.eql(u8, item.get("id").?.string, id)) saw = true;
    }
    try std.testing.expect(saw);

    const source = try std.fmt.allocPrint(arena, "subscription {{ book(id: \"{s}\") {{ title author }} }}", .{id});
    const event = execute(arena, source, null, null);
    try std.testing.expectEqualStrings("Dune", event.data.get("book").?.get("title").?.string);
    try std.testing.expectEqualStrings("Frank Herbert", event.data.get("book").?.get("author").?.string);

    const kindred = execute(arena, "subscription { book(id: \"2\") { title } }", null, null);
    try std.testing.expectEqualStrings("Kindred", kindred.data.get("book").?.get("title").?.string);

    const missing_arg = execute(arena, "mutation { addBook(title: \"Dune\") { title } }", null, null);
    try std.testing.expectEqualStrings("Field \"addBook\" argument \"author\" of type \"String!\" is required.", missing_arg.request_error);

    const wrong_root = execute(arena, "mutation { hello }", null, null);
    try std.testing.expectEqualStrings("Cannot query field \"hello\" on type \"Mutation\".", wrong_root.request_error);

    const two = execute(arena, "subscription { a: book(id: \"2\") { title } b: book(id: \"1\") { title } }", null, null);
    try std.testing.expectEqualStrings("A subscription must have exactly one root field.", two.request_error);
}
