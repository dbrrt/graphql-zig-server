export const fetchCommand = "zig fetch --save git+https://github.com/dbrrt/graphql-zig-server.git";

export const runCommand = "zig build run";

export const bindCommand = "zig build run -- --address 127.0.0.1 --port 8090";

export const helloCurl = `curl -sS http://127.0.0.1:8090/graphql \\
  -H 'content-type: application/json' \\
  -d '{"query":"{ hello }"}'`;

export const helloBody = `{"data":{"hello":"Hello from bolt"}}`;

export const bookCurl = `curl -sS http://127.0.0.1:8090/graphql \\
  -H 'content-type: application/json' \\
  -d '{"query":"query Book($id: ID!) { book(id: $id) { title author } }","variables":{"id":"2"}}'`;

export const bookBody = `{"data":{"book":{"title":"Kindred","author":"Octavia E. Butler"}}}`;

export const appBuild = `const graphql_server_dep = b.dependency("graphql_server", .{
    .target = target,
    .optimize = optimize,
});
exe.root_module.addImport("graphql_server", graphql_server_dep.module("graphql_server"));`;

export const appMain = `const std = @import("std");
const graphql_server = @import("graphql_server");

pub fn main(init: std.process.Init) !void {
    _ = init;
    try graphql_server.http.listen("127.0.0.1", 8090);
}`;

export const schemaFile = `const gql = @import("graphql_server").graphql;

fn hello(ctx: *gql.Ctx) gql.ResolverError!gql.Value {
    _ = ctx;
    return .{ .string = "Hello from bolt" };
}

pub const schema: gql.Schema = .{
    .query = "Query",
    .types = &.{
        .{
            .name = "Query",
            .fields = &.{
                .{ .name = "hello", .kind = .scalar, .resolve = hello },
            },
        },
    },
};`;
