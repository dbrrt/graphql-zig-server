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

export const queryFields = `.{ .name = "hello", .kind = .scalar, .resolve = hello },
.{ .name = "book", .kind = .object, .of = "Book", .resolve = book },
.{ .name = "books", .kind = .list_object, .of = "Book", .resolve = books },`;
