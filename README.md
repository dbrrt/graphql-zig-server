<h1 align="center">graphql-server</h1>

<p align="center">
<b>A GraphQL server on bolt.</b>
</p>

<p align="center">
  <a href="LICENSE"><img alt="License: Apache-2.0" src="https://img.shields.io/badge/License-Apache--2.0-blue.svg" /></a>
  <a href="https://ziglang.org/download/"><img alt="Zig 0.16.0" src="https://img.shields.io/badge/zig-0.16.0-f7a41d.svg" /></a>
</p>

<p align="center">
<a href="#build-from-source">Build from source</a> ·
<a href="#usage">Usage</a> ·
<a href="#license">License</a>
</p>

```bash
curl -sS http://127.0.0.1:8090/graphql \
  -H 'content-type: application/json' \
  -d '{"query":"{ hello }"}'
```

## Build from source

Zig 0.16.0. Bolt is a path dependency at `../bolt`. Clone [bolt](https://github.com/dbrrt/bolt) (`git@github.com:dbrrt/bolt.git`) beside this repository.

```bash
zig build run
```

`zig build run -- --address 127.0.0.1 --port 8090` changes the bind address. The default is `127.0.0.1:8090`.

| Task | Description |
| --- | --- |
| `zig build run` | Serve `POST` and `GET` `/graphql` |
| `zig build test` | Parser, schema, and HTTP tests |

## Usage

`POST /graphql` takes `application/json` with `query`, and optional `operationName` and `variables`. `GET /graphql?query=` takes the same fields in the query string. The response media type is `application/graphql-response+json`.

```bash
curl -sS http://127.0.0.1:8090/graphql \
  -H 'content-type: application/json' \
  -d '{"query":"query Book($id: ID!) { book(id: $id) { title author } }","variables":{"id":"2"}}'
```

`Query` serves `hello`, `book(id:)`, and `books`. Add a field on `Query` in `src/schema.zig`. A response larger than 256 KiB is rejected.

## License

[Apache-2.0](LICENSE). Contributions submitted for inclusion in graphql-server are licensed as Apache-2.0, with no additional terms.
