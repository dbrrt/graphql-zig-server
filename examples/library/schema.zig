//! The schema the guide builds, page by page. `zig build example` serves it.
//!
//!     type Query {
//!       hello: String
//!       book(id: ID!): Book
//!       books(author: String, first: Int): [Book]
//!     }
//!     type Mutation {
//!       addBook(title: String!, author: String!, acquired: Date!): Book
//!     }
//!     type Subscription {
//!       book(id: ID!): Book
//!     }
//!     type Book {
//!       id: ID
//!       title: String
//!       author: Author
//!       tags: [String]
//!       acquired: Date
//!     }
//!     type Author {
//!       name: String
//!       books: [Book]
//!     }
//!     scalar Date

const std = @import("std");
const gql = @import("graphql_server").graphql;

const query: gql.TypeDef = .{
    .name = "Query",
    .fields = &.{
        .{ .name = "hello", .resolve = hello },
        .{ .name = "book", .kind = .object, .of = "Book", .resolve = book },
        .{ .name = "books", .kind = .list_object, .of = "Book", .resolve = books },
    },
};

const mutation: gql.TypeDef = .{
    .name = "Mutation",
    .fields = &.{
        .{ .name = "addBook", .kind = .object, .of = "Book", .resolve = addBook },
    },
};

const subscription: gql.TypeDef = .{
    .name = "Subscription",
    .fields = &.{
        .{ .name = "book", .kind = .object, .of = "Book", .resolve = book },
    },
};

const book_type: gql.TypeDef = .{
    .name = "Book",
    .fields = &.{
        .{ .name = "id" },
        .{ .name = "title" },
        .{ .name = "author", .kind = .object, .of = "Author" },
        .{ .name = "tags" },
        .{ .name = "acquired" },
    },
};

const author_type: gql.TypeDef = .{
    .name = "Author",
    .fields = &.{
        .{ .name = "name" },
        .{ .name = "books", .kind = .list_object, .of = "Book", .resolve = authorBooks },
    },
};

pub const schema: gql.Schema = .{
    .query = "Query",
    .mutation = "Mutation",
    .subscription = "Subscription",
    .types = &.{ query, mutation, subscription, book_type, author_type },
};

const Date = struct {
    year: u16,
    month: u8,
    day: u8,
};

const Book = struct {
    id: u32,
    title: []const u8,
    author: []const u8,
    tags: []const []const u8 = &.{},
    acquired: Date,
};

const seed = [_]Book{
    .{
        .id = 1,
        .title = "The Left Hand of Darkness",
        .author = "Ursula K. Le Guin",
        .tags = &.{ "science fiction", "hainish cycle" },
        .acquired = .{ .year = 2024, .month = 1, .day = 15 },
    },
    .{
        .id = 2,
        .title = "Kindred",
        .author = "Octavia E. Butler",
        .tags = &.{"time travel"},
        .acquired = .{ .year = 2024, .month = 3, .day = 9 },
    },
    .{
        .id = 3,
        .title = "The Dispossessed",
        .author = "Ursula K. Le Guin",
        .tags = &.{ "science fiction", "hainish cycle" },
        .acquired = .{ .year = 2025, .month = 6, .day = 2 },
    },
};

const capacity = 64;

/// Every book. `addBook` appends and nothing is edited or removed, so a
/// reader takes the length under the lock and then reads without it.
var shelf = struct {
    lock: std.atomic.Mutex = .unlocked,
    books: [capacity]Book = seed ++ [_]Book{undefined} ** (capacity - seed.len),
    len: usize = seed.len,
}{};

fn lockShelf() void {
    while (!shelf.lock.tryLock()) std.atomic.spinLoopHint();
}

fn allBooks() []const Book {
    lockShelf();
    defer shelf.lock.unlock();
    return shelf.books[0..shelf.len];
}

const StoreError = error{ Full, OutOfMemory };

/// The strings arrive on the request arena, which is freed after the
/// response. A stored book keeps its own copies.
fn store(title: []const u8, author: []const u8, acquired: Date) StoreError!Book {
    const gpa = std.heap.smp_allocator;
    const title_copy = try gpa.dupe(u8, title);
    errdefer gpa.free(title_copy);
    const author_copy = try gpa.dupe(u8, author);
    errdefer gpa.free(author_copy);

    lockShelf();
    defer shelf.lock.unlock();
    if (shelf.len == shelf.books.len) return error.Full;
    const item = Book{
        .id = @intCast(shelf.len + 1),
        .title = title_copy,
        .author = author_copy,
        .acquired = acquired,
    };
    shelf.books[shelf.len] = item;
    shelf.len += 1;
    return item;
}

fn hello(ctx: *gql.Ctx) gql.ResolverError!gql.Value {
    _ = ctx;
    return .{ .string = "Hello from bolt" };
}

fn book(ctx: *gql.Ctx) gql.ResolverError!gql.Value {
    const id = try idArg(ctx, "id") orelse return missing(ctx, "id");
    for (allBooks()) |item| {
        if (item.id == id) return bookValue(ctx, item);
    }
    return .null;
}

fn books(ctx: *gql.Ctx) gql.ResolverError!gql.Value {
    const author = try textArg(ctx, "author");
    const first = try intArg(ctx, "first") orelse capacity;
    if (first < 0) return ctx.request("Argument \"first\" must not be negative.");

    var items: std.ArrayList(gql.Value) = .empty;
    for (allBooks()) |item| {
        if (items.items.len >= first) break;
        if (author) |name| {
            if (!std.mem.eql(u8, item.author, name)) continue;
        }
        try items.append(ctx.arena, try bookValue(ctx, item));
    }
    return .{ .list = try items.toOwnedSlice(ctx.arena) };
}

fn addBook(ctx: *gql.Ctx) gql.ResolverError!gql.Value {
    const title = try textArg(ctx, "title") orelse return missing(ctx, "title");
    const author = try textArg(ctx, "author") orelse return missing(ctx, "author");
    const acquired = try dateArg(ctx, "acquired") orelse return missing(ctx, "acquired");

    const item = store(title, author, acquired) catch |err| switch (err) {
        error.Full => return ctx.fail("The shelf is full."),
        error.OutOfMemory => return error.OutOfMemory,
    };
    return bookValue(ctx, item);
}

/// `Author.books`. `ctx.parent` is the author object that `bookValue` built.
fn authorBooks(ctx: *gql.Ctx) gql.ResolverError!gql.Value {
    const name = ctx.parent.get("name").?.string;
    var items: std.ArrayList(gql.Value) = .empty;
    for (allBooks()) |item| {
        if (!std.mem.eql(u8, item.author, name)) continue;
        try items.append(ctx.arena, try bookValue(ctx, item));
    }
    return .{ .list = try items.toOwnedSlice(ctx.arena) };
}

fn bookValue(ctx: *gql.Ctx, item: Book) gql.ResolverError!gql.Value {
    const tags = try ctx.arena.alloc(gql.Value, item.tags.len);
    for (item.tags, tags) |tag, *slot| slot.* = .{ .string = tag };

    const author = try ctx.arena.dupe(gql.Field, &.{
        .{ .name = "name", .value = .{ .string = item.author } },
    });

    const fields = try ctx.arena.dupe(gql.Field, &.{
        .{ .name = "id", .value = .{ .string = try std.fmt.allocPrint(ctx.arena, "{d}", .{item.id}) } },
        .{ .name = "title", .value = .{ .string = item.title } },
        .{ .name = "author", .value = .{ .object = author } },
        .{ .name = "tags", .value = .{ .list = tags } },
        .{ .name = "acquired", .value = try dateValue(ctx, item.acquired) },
    });
    return .{ .object = fields };
}

/// Date out: the value a resolver returns.
fn dateValue(ctx: *gql.Ctx, date: Date) gql.ResolverError!gql.Value {
    const text = try std.fmt.allocPrint(ctx.arena, "{d:0>4}-{d:0>2}-{d:0>2}", .{ date.year, date.month, date.day });
    return .{ .string = text };
}

/// Date in: an argument, or null when the argument is absent.
fn dateArg(ctx: *gql.Ctx, name: []const u8) gql.ResolverError!?Date {
    const text = try textArg(ctx, name) orelse return null;
    return parseDate(text) orelse badArg(ctx, name, "a date such as \"2024-03-09\"");
}

fn parseDate(text: []const u8) ?Date {
    if (text.len != 10) return null;
    for (text, 0..) |c, i| {
        const ok = if (i == 4 or i == 7) c == '-' else std.ascii.isDigit(c);
        if (!ok) return null;
    }
    const date = Date{
        .year = std.fmt.parseInt(u16, text[0..4], 10) catch return null,
        .month = std.fmt.parseInt(u8, text[5..7], 10) catch return null,
        .day = std.fmt.parseInt(u8, text[8..10], 10) catch return null,
    };
    if (date.month < 1 or date.month > 12 or date.day < 1 or date.day > 31) return null;
    return date;
}

/// A String argument, or null when it is absent or null.
fn textArg(ctx: *gql.Ctx, name: []const u8) gql.ResolverError!?[]const u8 {
    const value = ctx.arg(name) orelse return null;
    return switch (value) {
        .null => null,
        .string => |text| text,
        else => badArg(ctx, name, "a string"),
    };
}

/// An Int argument, or null when it is absent or null.
fn intArg(ctx: *gql.Ctx, name: []const u8) gql.ResolverError!?i64 {
    const value = ctx.arg(name) orelse return null;
    return switch (value) {
        .null => null,
        .int => |n| n,
        else => badArg(ctx, name, "an integer"),
    };
}

/// An ID argument. A client may write it as "2" or as 2.
fn idArg(ctx: *gql.Ctx, name: []const u8) gql.ResolverError!?u32 {
    const value = ctx.arg(name) orelse return null;
    return switch (value) {
        .null => null,
        .string => |text| std.fmt.parseInt(u32, text, 10) catch return badArg(ctx, name, "an ID"),
        .int => |n| std.math.cast(u32, n) orelse return badArg(ctx, name, "an ID"),
        else => badArg(ctx, name, "an ID"),
    };
}

fn missing(ctx: *gql.Ctx, name: []const u8) gql.ResolverError {
    const msg = std.fmt.allocPrint(ctx.arena, "Argument \"{s}\" is required.", .{name}) catch return error.OutOfMemory;
    return ctx.request(msg);
}

fn badArg(ctx: *gql.Ctx, name: []const u8, want: []const u8) gql.ResolverError {
    const msg = std.fmt.allocPrint(ctx.arena, "Argument \"{s}\" must be {s}.", .{ name, want }) catch return error.OutOfMemory;
    return ctx.request(msg);
}

test "a book by id, with its author's other books" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    const outcome = gql.execute(arena, &schema, "{ book(id: \"3\") { title author { name books { title } } } }", null, null);
    const found = outcome.data.get("book").?;
    try std.testing.expectEqualStrings("The Dispossessed", found.get("title").?.string);
    const author = found.get("author").?;
    try std.testing.expectEqualStrings("Ursula K. Le Guin", author.get("name").?.string);
    try std.testing.expectEqual(@as(usize, 2), author.get("books").?.list.len);

    const none = gql.execute(arena, &schema, "{ book(id: 99) { title } }", null, null);
    try std.testing.expect(none.data.get("book").? == .null);
}

test "books filters by author and stops at first" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    const vars = try std.json.parseFromSliceLeaky(std.json.Value, arena, "{\"author\":\"Ursula K. Le Guin\"}", .{});
    const by_author = gql.execute(arena, &schema, "query ($author: String) { books(author: $author) { title } }", null, vars);
    try std.testing.expectEqual(@as(usize, 2), by_author.data.get("books").?.list.len);

    const one = gql.execute(arena, &schema, "{ books(first: 1) { title tags acquired } }", null, null);
    const only = one.data.get("books").?.list[0];
    try std.testing.expectEqualStrings("The Left Hand of Darkness", only.get("title").?.string);
    try std.testing.expectEqualStrings("hainish cycle", only.get("tags").?.list[1].string);
    try std.testing.expectEqualStrings("2024-01-15", only.get("acquired").?.string);

    const negative = gql.execute(arena, &schema, "{ books(first: -1) { title } }", null, null);
    try std.testing.expectEqualStrings("Argument \"first\" must not be negative.", negative.request_error);
}

test "addBook stores a book and rejects a bad date" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    const created = gql.execute(
        arena,
        &schema,
        "mutation { addBook(title: \"Dawn\", author: \"Octavia E. Butler\", acquired: \"2026-12-14\") { id acquired } }",
        null,
        null,
    );
    const added = created.data.get("addBook").?;
    try std.testing.expectEqualStrings("2026-12-14", added.get("acquired").?.string);

    const source = try std.fmt.allocPrint(arena, "{{ book(id: \"{s}\") {{ title }} }}", .{added.get("id").?.string});
    const found = gql.execute(arena, &schema, source, null, null);
    try std.testing.expectEqualStrings("Dawn", found.data.get("book").?.get("title").?.string);

    const bad = gql.execute(arena, &schema, "mutation { addBook(title: \"Dawn\", author: \"x\", acquired: \"soon\") { id } }", null, null);
    try std.testing.expectEqualStrings("Argument \"acquired\" must be a date such as \"2024-03-09\".", bad.request_error);

    const absent = gql.execute(arena, &schema, "mutation { addBook(title: \"Dawn\") { id } }", null, null);
    try std.testing.expectEqualStrings("Argument \"author\" is required.", absent.request_error);
}
