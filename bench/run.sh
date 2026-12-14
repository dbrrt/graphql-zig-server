#!/bin/sh
# Local HTTP/1.1 keep-alive sample of the same schema and the same three queries.
# Each request sends the query text. One run on one machine is a sample, not a ranking.
set -eu
root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
cd "$root"

# One connection shows how long a query takes. The wide run is how many
# queries the process finishes when every core is busy. Pass --connections
# to measure only the wide run at that concurrency.
connections=256
warmup=2
duration=4
wide_only=0
while [ $# -gt 0 ]; do
    case "$1" in
        --connections) connections=$2; wide_only=1; shift 2 ;;
        --warmup) warmup=$2; shift 2 ;;
        --duration) duration=$2; shift 2 ;;
        *) echo "unknown argument: $1" >&2; exit 1 ;;
    esac
done

zig build -Doptimize=ReleaseFast
zig build -Doptimize=ReleaseFast load
(cd bench/node && npm install --silent)
(cd bench/go && go build -o gql-bench-go .)

wide=$connections
single=$(mktemp)
wide_rows=$(mktemp)
trap 'rm -f "$single" "$wide_rows"; if [ -n "${pid:-}" ]; then pkill -P "$pid" 2>/dev/null || true; kill "$pid" 2>/dev/null || true; fi' EXIT
rows=$wide_rows

cpus=$(sysctl -n hw.ncpu 2>/dev/null || nproc)
ulimit -n 8192 2>/dev/null || true
echo "cpus=${cpus} warmup=${warmup}s duration=${duration}s" >&2
echo "zig: ReleaseFast, one bolt worker per cpu. graphql-js: one Node process, then one process per cpu. graphql-go: GOMAXPROCS defaults to the cpu count." >&2

run_target() {
    name=$1
    port=$2
    shift 2
    "$@" >/tmp/gql-"$name".log 2>&1 &
    pid=$!
    i=0
    while ! curl -sf -o /dev/null --max-time 1 \
        -H 'content-type: application/json' \
        -d '{"query":"{ hello }"}' \
        "http://127.0.0.1:${port}/graphql"; do
        i=$((i + 1))
        if [ "$i" -ge 50 ]; then
            echo "$name did not start" >&2
            cat /tmp/gql-"$name".log >&2
            exit 1
        fi
        sleep 0.1
    done
    for query in hello book books; do
        ./zig-out/bin/gql-bench \
            --name "$name" \
            --query "$query" \
            --port "$port" \
            --connections "$connections" \
            --warmup "$warmup" \
            --duration "$duration" >>"$rows"
    done
    pkill -P "$pid" 2>/dev/null || true
    kill "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
    pid=
}

run_pass() {
    echo "connections=$1" >&2
    connections=$1
    run_target zig 8090 ./zig-out/bin/graphql-server --address 127.0.0.1 --port 8090
    run_target graphql-js 8092 env NODE_ENV=production node bench/node/server.mjs --port 8092
    run_target graphql-js-all 8093 env NODE_ENV=production node bench/node/server.mjs --cluster --port 8093
    run_target graphql-go 8091 ./bench/go/gql-bench-go --port 8091
}

print_table() {
    echo
    echo "$1"
    awk -F '\t' '
    BEGIN {
        printf "%-16s %-8s %10s %10s %10s %8s\n", "target", "query", "req/s", "p50", "p99", "errors"
        printf "%-16s %-8s %10s %10s %10s %8s\n", "----------------", "--------", "----------", "----------", "----------", "--------"
    }
    {
        printf "%-16s %-8s %10d %9dus %9dus %8d\n", $1, $2, $3, $4, $5, $6
    }
    ' "$2"
}

if [ "$wide_only" -eq 0 ]; then
    rows=$single
    run_pass 1
    print_table "One query at a time" "$single"
fi
rows=$wide_rows
run_pass "$wide"
print_table "All cores busy, ${wide} connections" "$wide_rows"
