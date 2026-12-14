# Parser, schema, HTTP, and benchmark-client tests
test:
    zig build test --summary all

# Serve the example app the docs build
example:
    zig build example

# Build the docs site
site:
    cd apps/site && npm ci && npm run build
