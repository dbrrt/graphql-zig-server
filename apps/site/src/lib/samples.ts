/**
 * Every code sample on the site. The Zig excerpts are copied from
 * `examples/library`, and each response is what that app returns.
 */

/** An operation, the variables sent with it, and the exact body the server returns. */
export interface Exchange {
  query: string;
  variables?: string;
  response: string;
  /** HTTP status when it is not 200. */
  status?: number;
}

export const fetchCommand = `zig fetch --save git+https://github.com/dbrrt/graphql-zig-server.git`;

export const runCommand = `zig build run`;

export const bindCommand = `zig build run -- --address 127.0.0.1 --port 8090`;

export const exampleCommand = `zig build example`;

export const testCommand = `zig build test`;

export const helloCurl = `curl -sS http://127.0.0.1:8090/graphql \\
  -H 'content-type: application/json' \\
  -d '{"query":"{ hello }"}'`;

export const helloBody = `{"data":{"hello":"Hello from bolt"}}`;

export const variablesCurl = `curl -sS http://127.0.0.1:8090/graphql \\
  -H 'content-type: application/json' \\
  -d '{"query":"query Book($id: ID!) { book(id: $id) { title } }","variables":{"id":"2"}}'`;

export const variablesBody = `{"data":{"book":{"title":"Kindred"}}}`;

export const getCurl = `curl -sS -G http://127.0.0.1:8090/graphql \\
  --data-urlencode 'query={ hello }'`;

export const appBuild = `const graphql_server_dep = b.dependency("graphql_server", .{
    .target = target,
    .optimize = optimize,
});
exe.root_module.addImport("graphql_server", graphql_server_dep.module("graphql_server"));`;

/** The whole of `src/schema.zig` in the quick start. */
export const quickSchema = `const gql = @import("graphql_server").graphql;

fn hello(ctx: *gql.Ctx) gql.ResolverError!gql.Value {
    _ = ctx;
    return .{ .string = "Hello from bolt" };
}

const query: gql.TypeDef = .{
    .name = "Query",
    .fields = &.{
        .{ .name = "hello", .resolve = hello },
    },
};

pub const schema: gql.Schema = .{
    .query = "Query",
    .types = &.{query},
};`;

/** The whole of `src/main.zig`. */
export const appMain = `const graphql_server = @import("graphql_server");
const schema = @import("schema.zig").schema;

pub fn main() !void {
    try graphql_server.http.serve(&schema, "127.0.0.1", 8090);
}`;

/** The schema the guide builds, in the GraphQL schema language. */
export const sdl = `type Query {
  hello: String
  book(id: ID!): Book
  books(author: String, first: Int): [Book]
}

type Mutation {
  addBook(title: String!, author: String!, acquired: Date!): Book
}

type Subscription {
  book(id: ID!): Book
}

type Book {
  id: ID
  title: String
  author: Author
  tags: [String]
  acquired: Date
}

type Author {
  name: String
  books: [Book]
}

scalar Date`;

export const schemaTypes = `const query: gql.TypeDef = .{
    .name = "Query",
    .fields = &.{
        .{ .name = "hello", .resolve = hello },
        .{ .name = "book", .kind = .object, .of = "Book", .resolve = book },
        .{ .name = "books", .kind = .list_object, .of = "Book", .resolve = books },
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
};`;

export const schemaRoot = `pub const schema: gql.Schema = .{
    .query = "Query",
    .mutation = "Mutation",
    .subscription = "Subscription",
    .types = &.{ query, mutation, subscription, book_type, author_type },
};`;

export const helloField = `const query: gql.TypeDef = .{
    .name = "Query",
    .fields = &.{
        .{ .name = "hello", .resolve = hello },
    },
};`;

export const helloResolver = `fn hello(ctx: *gql.Ctx) gql.ResolverError!gql.Value {
    _ = ctx;
    return .{ .string = "Hello from bolt" };
}`;

export const helloExchange: Exchange = {
  query: `{
  hello
}`,
  response: `{"data":{"hello":"Hello from bolt"}}`,
};

export const bookField = `.{ .name = "book", .kind = .object, .of = "Book", .resolve = book },`;

export const bookResolver = `fn book(ctx: *gql.Ctx) gql.ResolverError!gql.Value {
    const id = try idArg(ctx, "id") orelse return missing(ctx, "id");
    for (allBooks()) |item| {
        if (item.id == id) return bookValue(ctx, item);
    }
    return .null;
}`;

export const bookExchange: Exchange = {
  query: `{
  book(id: "2") {
    title
    author {
      name
    }
  }
}`,
  response: `{"data":{"book":{"title":"Kindred","author":{"name":"Octavia E. Butler"}}}}`,
};

export const booksField = `.{ .name = "books", .kind = .list_object, .of = "Book", .resolve = books },`;

export const booksResolver = `fn books(ctx: *gql.Ctx) gql.ResolverError!gql.Value {
    const author = try textArg(ctx, "author");
    const first = try intArg(ctx, "first") orelse capacity;
    if (first < 0) return ctx.request("Argument \\"first\\" must not be negative.");

    var items: std.ArrayList(gql.Value) = .empty;
    for (allBooks()) |item| {
        if (items.items.len >= first) break;
        if (author) |name| {
            if (!std.mem.eql(u8, item.author, name)) continue;
        }
        try items.append(ctx.arena, try bookValue(ctx, item));
    }
    return .{ .list = try items.toOwnedSlice(ctx.arena) };
}`;

export const booksExchange: Exchange = {
  query: `{
  books {
    id
    title
  }
}`,
  response: `{"data":{"books":[{"id":"1","title":"The Left Hand of Darkness"},{"id":"2","title":"Kindred"},{"id":"3","title":"The Dispossessed"}]}}`,
};

export const aliasExchange: Exchange = {
  query: `query Shelf {
  first: book(id: 1) {
    title
  }
  second: book(id: 2) {
    title
  }
  __typename
}`,
  response: `{"data":{"first":{"title":"The Left Hand of Darkness"},"second":{"title":"Kindred"},"__typename":"Query"}}`,
};

export const idArg = `/// An ID argument. A client may write it as "2" or as 2.
fn idArg(ctx: *gql.Ctx, name: []const u8) gql.ResolverError!?u32 {
    const value = ctx.arg(name) orelse return null;
    return switch (value) {
        .null => null,
        .string => |text| std.fmt.parseInt(u32, text, 10) catch return badArg(ctx, name, "an ID"),
        .int => |n| std.math.cast(u32, n) orelse return badArg(ctx, name, "an ID"),
        else => badArg(ctx, name, "an ID"),
    };
}`;

export const textArgs = `/// A String argument, or null when it is absent or null.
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
}`;

export const argErrors = `fn missing(ctx: *gql.Ctx, name: []const u8) gql.ResolverError {
    const msg = std.fmt.allocPrint(ctx.arena, "Argument \\"{s}\\" is required.", .{name}) catch return error.OutOfMemory;
    return ctx.request(msg);
}

fn badArg(ctx: *gql.Ctx, name: []const u8, want: []const u8) gql.ResolverError {
    const msg = std.fmt.allocPrint(ctx.arena, "Argument \\"{s}\\" must be {s}.", .{ name, want }) catch return error.OutOfMemory;
    return ctx.request(msg);
}`;

export const requiredLine = `const id = try idArg(ctx, "id") orelse return missing(ctx, "id");`;

export const optionalLines = `const author = try textArg(ctx, "author");
const first = try intArg(ctx, "first") orelse capacity;
if (first < 0) return ctx.request("Argument \\"first\\" must not be negative.");`;

export const filterExchange: Exchange = {
  query: `{
  books(author: "Ursula K. Le Guin", first: 1) {
    title
  }
}`,
  response: `{"data":{"books":[{"title":"The Left Hand of Darkness"}]}}`,
};

export const variablesExchange: Exchange = {
  query: `query Book($id: ID!) {
  book(id: $id) {
    title
    acquired
  }
}`,
  variables: `{"id":"2"}`,
  response: `{"data":{"book":{"title":"Kindred","acquired":"2024-03-09"}}}`,
};

export const missingArgExchange: Exchange = {
  query: `{
  book {
    title
  }
}`,
  response: `{"errors":[{"message":"Argument \\"id\\" is required."}]}`,
  status: 400,
};

/** Not part of the example app. Compiled and run on its own. */
export const inputField = `/// One field of an input object, or null when it is absent.
fn inputField(input: gql.Input, name: []const u8) ?gql.Input {
    if (input != .object) return null;
    for (input.object) |field| {
        if (std.mem.eql(u8, field.name, name)) return field.value;
    }
    return null;
}`;

export const objectTypes = `const book_type: gql.TypeDef = .{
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
};`;

export const bookStruct = `const Book = struct {
    id: u32,
    title: []const u8,
    author: []const u8,
    tags: []const []const u8 = &.{},
    acquired: Date,
};`;

export const bookValue = `fn bookValue(ctx: *gql.Ctx, item: Book) gql.ResolverError!gql.Value {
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
}`;

export const authorBooks = `/// \`Author.books\`. \`ctx.parent\` is the author object that \`bookValue\` built.
fn authorBooks(ctx: *gql.Ctx) gql.ResolverError!gql.Value {
    const name = ctx.parent.get("name").?.string;
    var items: std.ArrayList(gql.Value) = .empty;
    for (allBooks()) |item| {
        if (!std.mem.eql(u8, item.author, name)) continue;
        try items.append(ctx.arena, try bookValue(ctx, item));
    }
    return .{ .list = try items.toOwnedSlice(ctx.arena) };
}`;

export const nestedExchange: Exchange = {
  query: `{
  book(id: "1") {
    title
    author {
      name
      books {
        title
      }
    }
  }
}`,
  response: `{"data":{"book":{"title":"The Left Hand of Darkness","author":{"name":"Ursula K. Le Guin","books":[{"title":"The Left Hand of Darkness"},{"title":"The Dispossessed"}]}}}}`,
};

export const nullExchange: Exchange = {
  query: `{
  book(id: "99") {
    title
  }
}`,
  response: `{"data":{"book":null}}`,
};

export const tagsLines = `const tags = try ctx.arena.alloc(gql.Value, item.tags.len);
for (item.tags, tags) |tag, *slot| slot.* = .{ .string = tag };`;

export const tagsExchange: Exchange = {
  query: `{
  book(id: "3") {
    title
    tags
  }
}`,
  response: `{"data":{"book":{"title":"The Dispossessed","tags":["science fiction","hainish cycle"]}}}`,
};

export const dateScalar = `const Date = struct {
    year: u16,
    month: u8,
    day: u8,
};

/// Date out: the value a resolver returns.
fn dateValue(ctx: *gql.Ctx, date: Date) gql.ResolverError!gql.Value {
    const text = try std.fmt.allocPrint(ctx.arena, "{d:0>4}-{d:0>2}-{d:0>2}", .{ date.year, date.month, date.day });
    return .{ .string = text };
}

/// Date in: an argument, or null when the argument is absent.
fn dateArg(ctx: *gql.Ctx, name: []const u8) gql.ResolverError!?Date {
    const text = try textArg(ctx, name) orelse return null;
    return parseDate(text) orelse badArg(ctx, name, "a date such as \\"2024-03-09\\"");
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
}`;

export const dateExchange: Exchange = {
  query: `{
  book(id: "2") {
    title
    acquired
  }
}`,
  response: `{"data":{"book":{"title":"Kindred","acquired":"2024-03-09"}}}`,
};

export const badDateExchange: Exchange = {
  query: `mutation {
  addBook(title: "Dawn", author: "Octavia E. Butler", acquired: "soon") {
    id
  }
}`,
  response: `{"errors":[{"message":"Argument \\"acquired\\" must be a date such as \\"2024-03-09\\"."}]}`,
  status: 400,
};

/** Not part of the example app. Compiled and run on its own. */
export const orderArg = `const Order = enum { TITLE, ACQUIRED };

/// \`orderBy: TITLE\` in a document, or "TITLE" sent as a variable.
fn orderArg(ctx: *gql.Ctx, name: []const u8) gql.ResolverError!?Order {
    const value = ctx.arg(name) orelse return null;
    const text = switch (value) {
        .null => return null,
        .enum_name, .string => |text| text,
        else => return badArg(ctx, name, "TITLE or ACQUIRED"),
    };
    return std.meta.stringToEnum(Order, text) orelse badArg(ctx, name, "TITLE or ACQUIRED");
}`;

export const mutationType = `const mutation: gql.TypeDef = .{
    .name = "Mutation",
    .fields = &.{
        .{ .name = "addBook", .kind = .object, .of = "Book", .resolve = addBook },
    },
};

pub const schema: gql.Schema = .{
    .query = "Query",
    .mutation = "Mutation",
    .subscription = "Subscription",
    .types = &.{ query, mutation, subscription, book_type, author_type },
};`;

export const addBookResolver = `fn addBook(ctx: *gql.Ctx) gql.ResolverError!gql.Value {
    const title = try textArg(ctx, "title") orelse return missing(ctx, "title");
    const author = try textArg(ctx, "author") orelse return missing(ctx, "author");
    const acquired = try dateArg(ctx, "acquired") orelse return missing(ctx, "acquired");

    const item = store(title, author, acquired) catch |err| switch (err) {
        error.Full => return ctx.fail("The shelf is full."),
        error.OutOfMemory => return error.OutOfMemory,
    };
    return bookValue(ctx, item);
}`;

export const addBookExchange: Exchange = {
  query: `mutation {
  addBook(title: "Dawn", author: "Octavia E. Butler", acquired: "2026-12-14") {
    id
    title
    acquired
  }
}`,
  response: `{"data":{"addBook":{"id":"4","title":"Dawn","acquired":"2026-12-14"}}}`,
};

export const storeFn = `const StoreError = error{ Full, OutOfMemory };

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
}`;

export const shelfState = `const capacity = 64;

/// Every book. \`addBook\` appends and nothing is edited or removed, so a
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
}`;

export const twoMutationsExchange: Exchange = {
  query: `mutation {
  first: addBook(title: "Parable of the Sower", author: "Octavia E. Butler", acquired: "2026-12-14") {
    id
  }
  second: addBook(title: "Parable of the Talents", author: "Octavia E. Butler", acquired: "2026-12-14") {
    id
  }
}`,
  response: `{"data":{"first":{"id":"5"},"second":{"id":"6"}}}`,
};

export const subscriptionType = `const subscription: gql.TypeDef = .{
    .name = "Subscription",
    .fields = &.{
        .{ .name = "book", .kind = .object, .of = "Book", .resolve = book },
    },
};`;

export const subscriptionExchange: Exchange = {
  query: `subscription {
  book(id: "2") {
    title
  }
}`,
  response: `{"data":{"book":{"title":"Kindred"}}}`,
};

export const twoRootsExchange: Exchange = {
  query: `subscription {
  a: book(id: "1") {
    title
  }
  b: book(id: "2") {
    title
  }
}`,
  response: `{"errors":[{"message":"A subscription must have exactly one root field."}]}`,
  status: 400,
};

export const requestLine = `if (first < 0) return ctx.request("Argument \\"first\\" must not be negative.");`;

export const failLines = `const item = store(title, author, acquired) catch |err| switch (err) {
    error.Full => return ctx.fail("The shelf is full."),
    error.OutOfMemory => return error.OutOfMemory,
};`;

export const fullBody = `{"errors":[{"message":"The shelf is full."}],"data":null}`;

export const unknownFieldExchange: Exchange = {
  query: `{
  nope
}`,
  response: `{"errors":[{"message":"Cannot query field \\"nope\\" on type \\"Query\\"."}]}`,
  status: 400,
};

export const testStep = `const schema_tests = b.addTest(.{
    .root_module = b.createModule(.{
        .root_source_file = b.path("src/schema.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "graphql_server", .module = graphql_server_dep.module("graphql_server") },
        },
    }),
});
const test_step = b.step("test", "Run the schema tests");
test_step.dependOn(&b.addRunArtifact(schema_tests).step);`;

export const testBook = `test "a book by id, with its author's other books" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    const outcome = gql.execute(arena, &schema, "{ book(id: \\"3\\") { title author { name books { title } } } }", null, null);
    const found = outcome.data.get("book").?;
    try std.testing.expectEqualStrings("The Dispossessed", found.get("title").?.string);
    const author = found.get("author").?;
    try std.testing.expectEqualStrings("Ursula K. Le Guin", author.get("name").?.string);
    try std.testing.expectEqual(@as(usize, 2), author.get("books").?.list.len);
}`;

export const testVariables = `const vars = try std.json.parseFromSliceLeaky(std.json.Value, arena, "{\\"author\\":\\"Ursula K. Le Guin\\"}", .{});
const by_author = gql.execute(arena, &schema, "query ($author: String) { books(author: $author) { title } }", null, vars);
try std.testing.expectEqual(@as(usize, 2), by_author.data.get("books").?.list.len);`;

export const testError = `const negative = gql.execute(arena, &schema, "{ books(first: -1) { title } }", null, null);
try std.testing.expectEqualStrings("Argument \\"first\\" must not be negative.", negative.request_error);`;
