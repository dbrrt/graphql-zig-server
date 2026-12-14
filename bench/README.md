# Load sample

`sh bench/run.sh` builds graphql-server in ReleaseFast, the Node server, and the Go server, then points `gql-bench` at each one.

Each request is `POST /graphql` with the query text in a JSON body, on an HTTP/1.1 keep-alive connection, one request in flight. The documents are `{ hello }`, `{ book(id: "2") { title author } }`, and `{ books { id title author } }`. The schema and rows match `src/schema.zig`. A response counts when the status is 200, the body contains the expected text, and the body has no `errors` field.

The first pass uses one connection. The second uses 256. Both warm up for 2 seconds and measure for 4 seconds. Requests per second is the count of accepted responses divided by 4. The client also keeps a latency histogram. p50 and p99 are the top of the bucket that holds that rank: 1 µs through 1 ms, then 100 µs, then 1 ms.

This sample ran on an Apple M4 Pro with 12 cores. graphql-server uses one bolt worker per core. graphql-js 16.15.0 runs on Node 24.19.0, once as one process and once as one process per core. graphql-go 1.11.2 runs on Go 1.27.4 with `GOMAXPROCS` at the core count.

On one connection, graphql-js with one process per core finished `hello`, `book`, and `books` at 13,475, 12,241, and 10,677 requests per second. The README table for that pass uses the single process.

The sample times HTTP/1.1 POST of those three documents. It leaves out HTTP/2, TLS, `GET`, variables, and a document the server has already parsed.
