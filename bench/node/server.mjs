import cluster from "node:cluster";
import { createServer } from "node:http";
import { availableParallelism } from "node:os";
import { buildSchema, graphql } from "graphql";

// Same schema and rows as src/schema.zig. The query text is parsed on every
// request, which is what a server does when the client sends the document.
const schema = buildSchema(`
  type Book {
    id: ID!
    title: String!
    author: String!
  }
  type Query {
    hello: String!
    book(id: ID!): Book
    books: [Book!]!
  }
`);

const catalog = [
  { id: "1", title: "The Left Hand of Darkness", author: "Ursula K. Le Guin" },
  { id: "2", title: "Kindred", author: "Octavia E. Butler" },
  { id: "3", title: "The Dispossessed", author: "Ursula K. Le Guin" },
];

const root = {
  hello: () => "Hello from bolt",
  book: ({ id }) => catalog.find((item) => item.id === String(id)) ?? null,
  books: () => catalog,
};

function listenPort() {
  const index = process.argv.indexOf("--port");
  if (index < 0 || index + 1 >= process.argv.length) return 8092;
  return Number(process.argv[index + 1]);
}

if (process.argv.includes("--cluster") && cluster.isPrimary) {
  const workers = availableParallelism();
  for (let i = 0; i < workers; i++) cluster.fork();
} else {
  const server = createServer(async (req, res) => {
    if (req.url !== "/graphql" || req.method !== "POST") {
      res.writeHead(404, { "content-type": "text/plain; charset=utf-8" });
      res.end("not found\n");
      return;
    }
    const chunks = [];
    for await (const chunk of req) chunks.push(chunk);
    let body;
    try {
      body = JSON.parse(Buffer.concat(chunks).toString("utf8"));
    } catch {
      const message = '{"errors":[{"message":"request body is not JSON."}]}';
      res.writeHead(400, {
        "content-type": "application/json; charset=utf-8",
        "content-length": Buffer.byteLength(message),
      });
      res.end(message);
      return;
    }
    const result = await graphql({
      schema,
      source: body.query ?? "",
      rootValue: root,
      variableValues: body.variables,
    });
    const json = JSON.stringify(result);
    res.writeHead(result.errors ? 400 : 200, {
      "content-type": "application/json; charset=utf-8",
      "content-length": Buffer.byteLength(json),
    });
    res.end(json);
  });
  server.listen(listenPort(), "127.0.0.1");
}
