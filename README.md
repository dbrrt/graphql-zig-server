<h1 align="center">graphql-server</h1>

<p align="center">
<b>A GraphQL server on bolt for Zig.</b>
</p>

<p align="center">
  <a href="LICENSE"><img alt="License: Apache-2.0" src="https://img.shields.io/badge/License-Apache--2.0-blue.svg" /></a>
  <a href="https://ziglang.org/download/"><img alt="Zig 0.16.0" src="https://img.shields.io/badge/zig-0.16.0-f7a41d.svg" /></a>
</p>

<p align="center">
<a href="#build-from-source">Build from source</a> ·
<a href="#usage">Usage</a> ·
<a href="#benchmarks">Benchmarks</a> ·
<a href="#license">License</a>
</p>

```bash
curl -sS http://127.0.0.1:8090/graphql \
  -H 'content-type: application/json' \
  -d '{"query":"{ hello }"}'
```

## Build from source

Zig 0.16.0. `zig build` fetches [bolt](https://github.com/dbrrt/bolt) (`git@github.com:dbrrt/bolt.git`).

```bash
zig build run
```

`zig build run -- --address 127.0.0.1 --port 8090` changes the bind address. The default is `127.0.0.1:8090`.

| Task | Description |
| --- | --- |
| `zig build run` | Serve `POST` and `GET` `/graphql` |
| `zig build example` | Serve `examples/library`, the app the docs build |
| `zig build test` | Parser, schema, HTTP, and example tests |

## Usage

`POST /graphql` takes `application/json` with `query`, and optional `operationName` and `variables`. `GET /graphql?query=` takes the same fields in the query string. The response media type is `application/graphql-response+json`.

```bash
curl -sS http://127.0.0.1:8090/graphql \
  -H 'content-type: application/json' \
  -d '{"query":"query Book($id: ID!) { book(id: $id) { title author } }","variables":{"id":"2"}}'
```

Ask for `hello`, one book, or the list. `addBook` takes a title and an author, stores the book, and returns it. A subscription returns that book once. A long string or a long list comes back in one response.

## Use it in your app

`graphql_server.http.serve(&schema, "127.0.0.1", 8090)` serves your own schema. The [docs](https://dbrrt.github.io/graphql-zig-server/docs/) cover queries, arguments, objects, scalars, mutations, subscriptions, errors, and testing, and `examples/library` is the finished app.

## Benchmarks

`sh bench/run.sh` times `hello`, `book`, and `books` on loopback, one keep-alive connection and then 256: each cell is completed requests per second, and this run is not a ranking ([method](bench/README.md)).

One connection

| Target | hello | book | books |
| --- | ---: | ---: | ---: |
| **graphql-server 0.0.0** | **60,023** | **58,615** | **55,096** |
| graphql-go 1.11.2 | 28,634 | 26,134 | 29,380 |
| graphql-js 16.15.0 | 13,417 | 12,411 | 11,884 |

256 connections

| Target | hello | book | books |
| --- | ---: | ---: | ---: |
| **graphql-server 0.0.0** | **159,877** | **161,721** | **157,347** |
| graphql-go 1.11.2 | 133,315 | 122,116 | 119,108 |
| graphql-js 16.15.0, one process per core | 79,491 | 65,620 | 71,918 |
| graphql-js 16.15.0 | 16,143 | 14,599 | 14,214 |

## License

[Apache-2.0](LICENSE). Contributions submitted for inclusion in graphql-server are licensed as Apache-2.0, with no additional terms.
