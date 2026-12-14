const graphql_server = @import("graphql_server");
const schema = @import("schema.zig").schema;

pub fn main() !void {
    try graphql_server.http.serve(&schema, "127.0.0.1", 8090);
}
