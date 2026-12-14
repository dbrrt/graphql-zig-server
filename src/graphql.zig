const std = @import("std");

pub const ResolverError = error{
    Request,
    Failed,
    OutOfMemory,
};

pub const ResolveFn = *const fn (ctx: *Ctx) ResolverError!Value;

pub const Kind = enum {
    scalar,
    object,
    list_object,
};

pub const FieldDef = struct {
    name: []const u8,
    kind: Kind = .scalar,
    /// Object type name when `kind` is `.object` or `.list_object`.
    of: []const u8 = "",
    resolve: ?ResolveFn = null,
};

pub const TypeDef = struct {
    name: []const u8,
    fields: []const FieldDef,

    pub fn field(self: *const TypeDef, name: []const u8) ?*const FieldDef {
        for (self.fields) |*item| {
            if (std.mem.eql(u8, item.name, name)) return item;
        }
        return null;
    }
};

pub const Schema = struct {
    query: []const u8,
    /// Empty when the schema has no mutation root.
    mutation: []const u8 = "",
    /// Empty when the schema has no subscription root.
    subscription: []const u8 = "",
    types: []const TypeDef,

    pub fn get(self: *const Schema, name: []const u8) ?*const TypeDef {
        for (self.types) |*ty| {
            if (std.mem.eql(u8, ty.name, name)) return ty;
        }
        return null;
    }
};

pub const Field = struct {
    name: []const u8,
    value: Value,
};

pub const Value = union(enum) {
    null,
    bool: bool,
    int: i64,
    float: f64,
    string: []const u8,
    list: []Value,
    object: []Field,

    pub fn get(self: Value, name: []const u8) ?Value {
        if (self != .object) return null;
        for (self.object) |item| {
            if (std.mem.eql(u8, item.name, name)) return item.value;
        }
        return null;
    }
};

pub const Input = union(enum) {
    null,
    bool: bool,
    int: i64,
    float: f64,
    string: []const u8,
    enum_name: []const u8,
    list: []Input,
    object: []Arg,
    variable: []const u8,
};

pub const Arg = struct {
    name: []const u8,
    value: Input,
};

pub const Ctx = struct {
    arena: std.mem.Allocator,
    parent: Value = .null,
    args: []const Arg = &.{},
    msg: ?[]const u8 = null,

    pub fn arg(self: *const Ctx, name: []const u8) ?Input {
        for (self.args) |item| {
            if (std.mem.eql(u8, item.name, name)) return item.value;
        }
        return null;
    }

    pub fn request(self: *Ctx, msg: []const u8) ResolverError {
        self.msg = msg;
        return error.Request;
    }

    pub fn fail(self: *Ctx, msg: []const u8) ResolverError {
        self.msg = msg;
        return error.Failed;
    }
};

pub const OperationType = enum { query, mutation, subscription };

pub const Selection = struct {
    alias: ?[]const u8 = null,
    name: []const u8,
    args: []Arg = &.{},
    selection: []Selection = &.{},
};

pub const Document = struct {
    op: OperationType,
    name: ?[]const u8 = null,
    selection: []Selection,
};

pub const ParseOutcome = union(enum) {
    ok: Document,
    err: []const u8,
    oom,
};

pub const Outcome = union(enum) {
    data: Value,
    request_error: []const u8,
    exec_error: []const u8,
    oom,
};

pub fn parse(arena: std.mem.Allocator, source: []const u8) ParseOutcome {
    var parser = Parser{ .src = source, .arena = arena };
    const doc = parser.parseDocument() catch |err| switch (err) {
        error.Parse => return .{ .err = parser.msg },
        error.OutOfMemory => return .oom,
    };
    return .{ .ok = doc };
}

pub fn execute(
    arena: std.mem.Allocator,
    schema: *const Schema,
    source: []const u8,
    operation_name: ?[]const u8,
    variables: ?std.json.Value,
) Outcome {
    const parsed = parse(arena, source);
    const doc = switch (parsed) {
        .ok => |doc| doc,
        .err => |msg| return .{ .request_error = msg },
        .oom => return .oom,
    };
    if (operation_name) |want| {
        const have = doc.name orelse return .{ .request_error = "This document does not name an operation." };
        if (!std.mem.eql(u8, want, have)) return .{ .request_error = "The operation name does not match the document." };
    }
    const root_name = switch (doc.op) {
        .query => schema.query,
        .mutation => schema.mutation,
        .subscription => schema.subscription,
    };
    if (root_name.len == 0) {
        const msg: []const u8 = switch (doc.op) {
            .query => "The schema has no query type.",
            .mutation => "The schema has no mutation type.",
            .subscription => "The schema has no subscription type.",
        };
        return .{ .request_error = msg };
    }
    if (doc.op == .subscription and doc.selection.len != 1) {
        return .{ .request_error = "A subscription must have exactly one root field." };
    }
    const root_ty = schema.get(root_name) orelse {
        const msg: []const u8 = switch (doc.op) {
            .query => "The schema has no query type.",
            .mutation => "The schema has no mutation type.",
            .subscription => "The schema has no subscription type.",
        };
        return .{ .request_error = msg };
    };
    if (validate(arena, schema, root_ty, doc.selection)) |msg| return .{ .request_error = msg };
    var ctx = Ctx{ .arena = arena };
    const data = execObject(arena, schema, root_ty, .null, doc.selection, variables, &ctx) catch |err| switch (err) {
        error.OutOfMemory => return .oom,
        error.Request => return .{ .request_error = ctx.msg orelse "bad request" },
        error.Failed => return .{ .exec_error = ctx.msg orelse "resolver failed" },
    };
    return .{ .data = data };
}

pub fn writeData(dst: anytype, value: Value) bool {
    return dst.append("{\"data\":") and writeValue(dst, value) and dst.appendByte('}');
}

pub fn writeErrors(dst: anytype, message: []const u8, null_data: bool) bool {
    if (!dst.append("{\"errors\":[{\"message\":")) return false;
    if (!writeString(dst, message)) return false;
    if (null_data) return dst.append("}],\"data\":null}");
    return dst.append("}]}");
}

fn writeValue(dst: anytype, value: Value) bool {
    switch (value) {
        .null => return dst.append("null"),
        .bool => |bit| return dst.append(if (bit) "true" else "false"),
        .int => |n| return dst.appendFmt("{d}", .{n}),
        .float => |n| return dst.appendFmt("{d}", .{n}),
        .string => |s| return writeString(dst, s),
        .list => |items| {
            if (!dst.appendByte('[')) return false;
            for (items, 0..) |item, i| {
                if (i != 0 and !dst.appendByte(',')) return false;
                if (!writeValue(dst, item)) return false;
            }
            return dst.appendByte(']');
        },
        .object => |fields| {
            if (!dst.appendByte('{')) return false;
            for (fields, 0..) |item, i| {
                if (i != 0 and !dst.appendByte(',')) return false;
                if (!writeString(dst, item.name)) return false;
                if (!dst.appendByte(':')) return false;
                if (!writeValue(dst, item.value)) return false;
            }
            return dst.appendByte('}');
        },
    }
}

fn writeString(dst: anytype, text: []const u8) bool {
    if (!dst.appendByte('"')) return false;
    for (text) |c| {
        const ok = switch (c) {
            '"' => dst.append("\\\""),
            '\\' => dst.append("\\\\"),
            '\n' => dst.append("\\n"),
            '\r' => dst.append("\\r"),
            '\t' => dst.append("\\t"),
            else => if (c < 0x20) dst.appendFmt("\\u{x:0>4}", .{c}) else dst.appendByte(c),
        };
        if (!ok) return false;
    }
    return dst.appendByte('"');
}

const ExecFailure = error{ OutOfMemory, Request, Failed };

fn execObject(
    arena: std.mem.Allocator,
    schema: *const Schema,
    ty: *const TypeDef,
    parent: Value,
    selections: []const Selection,
    variables: ?std.json.Value,
    ctx: *Ctx,
) ExecFailure!Value {
    const fields = try arena.alloc(Field, selections.len);
    for (selections, 0..) |sel, i| {
        fields[i] = .{
            .name = sel.alias orelse sel.name,
            .value = try execField(arena, schema, ty, parent, sel, variables, ctx),
        };
    }
    return .{ .object = fields };
}

fn execField(
    arena: std.mem.Allocator,
    schema: *const Schema,
    ty: *const TypeDef,
    parent: Value,
    sel: Selection,
    variables: ?std.json.Value,
    ctx: *Ctx,
) ExecFailure!Value {
    if (std.mem.eql(u8, sel.name, "__typename")) return .{ .string = ty.name };
    const fdef = ty.field(sel.name).?;
    const raw = if (fdef.resolve) |resolve| blk: {
        const bound = try bindArgs(arena, sel.args, variables, ctx);
        ctx.* = .{
            .arena = arena,
            .parent = parent,
            .args = bound,
            .msg = null,
        };
        break :blk resolve(ctx) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            error.Request => return error.Request,
            error.Failed => return error.Failed,
        };
    } else parent.get(sel.name) orelse {
        ctx.msg = "A selected field is missing from the parent object.";
        return error.Failed;
    };

    switch (fdef.kind) {
        .scalar => return raw,
        .object => {
            if (raw == .null) return .null;
            if (raw != .object) {
                ctx.msg = "A field resolved to a scalar where an object was required.";
                return error.Failed;
            }
            const child = schema.get(fdef.of).?;
            return execObject(arena, schema, child, raw, sel.selection, variables, ctx);
        },
        .list_object => {
            if (raw == .null) return .null;
            if (raw != .list) {
                ctx.msg = "A field resolved to a scalar where a list was required.";
                return error.Failed;
            }
            const child = schema.get(fdef.of).?;
            const items = try arena.alloc(Value, raw.list.len);
            for (raw.list, 0..) |item, i| {
                if (item == .null) {
                    items[i] = .null;
                    continue;
                }
                if (item != .object) {
                    ctx.msg = "A list element was not an object.";
                    return error.Failed;
                }
                items[i] = try execObject(arena, schema, child, item, sel.selection, variables, ctx);
            }
            return .{ .list = items };
        },
    }
}

fn bindArgs(
    arena: std.mem.Allocator,
    args: []const Arg,
    variables: ?std.json.Value,
    ctx: *Ctx,
) ExecFailure![]Arg {
    const out = try arena.alloc(Arg, args.len);
    for (args, 0..) |item, i| {
        out[i] = .{
            .name = item.name,
            .value = try bindInput(arena, item.value, variables, ctx),
        };
    }
    return out;
}

fn bindInput(
    arena: std.mem.Allocator,
    value: Input,
    variables: ?std.json.Value,
    ctx: *Ctx,
) ExecFailure!Input {
    switch (value) {
        .variable => |name| {
            const bag = variables orelse {
                ctx.msg = "A variable was used but the request has no variables.";
                return error.Request;
            };
            if (bag != .object) {
                ctx.msg = "Variables must be an object.";
                return error.Request;
            }
            const found = bag.object.get(name) orelse {
                ctx.msg = try std.fmt.allocPrint(arena, "Variable \"{s}\" is not defined.", .{name});
                return error.Request;
            };
            return inputFromJson(arena, found) catch |err| switch (err) {
                error.Failed => {
                    ctx.msg = "A variable contains an unsupported number.";
                    return error.Failed;
                },
                else => |e| return e,
            };
        },
        .list => |items| {
            const out = try arena.alloc(Input, items.len);
            for (items, 0..) |item, i| out[i] = try bindInput(arena, item, variables, ctx);
            return .{ .list = out };
        },
        .object => |fields| {
            const out = try arena.alloc(Arg, fields.len);
            for (fields, 0..) |item, i| {
                out[i] = .{
                    .name = item.name,
                    .value = try bindInput(arena, item.value, variables, ctx),
                };
            }
            return .{ .object = out };
        },
        else => return value,
    }
}

fn inputFromJson(arena: std.mem.Allocator, value: std.json.Value) ExecFailure!Input {
    return switch (value) {
        .null => .null,
        .bool => |bit| .{ .bool = bit },
        .integer => |n| .{ .int = n },
        .float => |n| .{ .float = n },
        .number_string => |text| blk: {
            if (std.fmt.parseInt(i64, text, 10)) |n| break :blk .{ .int = n } else |_| {}
            const n = std.fmt.parseFloat(f64, text) catch {
                return error.Failed;
            };
            break :blk .{ .float = n };
        },
        .string => |text| .{ .string = text },
        .array => |items| blk: {
            const out = try arena.alloc(Input, items.items.len);
            for (items.items, 0..) |item, i| out[i] = try inputFromJson(arena, item);
            break :blk .{ .list = out };
        },
        .object => |obj| blk: {
            var list: std.ArrayList(Arg) = .empty;
            var it = obj.iterator();
            while (it.next()) |entry| {
                try list.append(arena, .{
                    .name = entry.key_ptr.*,
                    .value = try inputFromJson(arena, entry.value_ptr.*),
                });
            }
            break :blk .{ .object = try list.toOwnedSlice(arena) };
        },
    };
}

fn validate(
    arena: std.mem.Allocator,
    schema: *const Schema,
    ty: *const TypeDef,
    selections: []const Selection,
) ?[]const u8 {
    for (selections, 0..) |sel, i| {
        const response_name = sel.alias orelse sel.name;
        for (selections[0..i]) |earlier| {
            const earlier_name = earlier.alias orelse earlier.name;
            if (std.mem.eql(u8, response_name, earlier_name)) {
                return std.fmt.allocPrint(arena, "Field \"{s}\" is duplicated.", .{response_name}) catch return "out of memory";
            }
        }
        if (std.mem.eql(u8, sel.name, "__typename")) {
            if (sel.args.len != 0) return "__typename does not accept arguments.";
            if (sel.selection.len != 0) return "__typename must not have a selection set.";
            continue;
        }
        const fdef = ty.field(sel.name) orelse {
            return std.fmt.allocPrint(arena, "Cannot query field \"{s}\" on type \"{s}\".", .{ sel.name, ty.name }) catch return "out of memory";
        };
        switch (fdef.kind) {
            .scalar => {
                if (sel.selection.len != 0) {
                    return std.fmt.allocPrint(arena, "Field \"{s}\" must not have a selection set.", .{sel.name}) catch return "out of memory";
                }
            },
            .object, .list_object => {
                if (sel.selection.len == 0) {
                    return std.fmt.allocPrint(arena, "Field \"{s}\" must have a selection of subfields.", .{sel.name}) catch return "out of memory";
                }
                const child = schema.get(fdef.of) orelse return "The schema is missing an object type.";
                if (validate(arena, schema, child, sel.selection)) |msg| return msg;
            },
        }
    }
    return null;
}

const Parser = struct {
    src: []const u8,
    i: usize = 0,
    arena: std.mem.Allocator,
    msg: []const u8 = "invalid document",

    const Error = error{ Parse, OutOfMemory };

    fn fail(self: *Parser, msg: []const u8) Error {
        self.msg = msg;
        return error.Parse;
    }

    fn skip(self: *Parser) void {
        while (self.i < self.src.len) {
            const c = self.src[self.i];
            if (c == '#') {
                while (self.i < self.src.len and self.src[self.i] != '\n') self.i += 1;
                continue;
            }
            if (c == ' ' or c == '\t' or c == '\n' or c == '\r' or c == ',') {
                self.i += 1;
                continue;
            }
            return;
        }
    }

    fn peek(self: *Parser) ?u8 {
        self.skip();
        if (self.i >= self.src.len) return null;
        return self.src[self.i];
    }

    fn eat(self: *Parser, c: u8) bool {
        self.skip();
        if (self.i < self.src.len and self.src[self.i] == c) {
            self.i += 1;
            return true;
        }
        return false;
    }

    fn parseDocument(self: *Parser) Error!Document {
        var op: OperationType = .query;
        var name: ?[]const u8 = null;
        if (self.peek() != '{') {
            const kw = try self.parseName();
            if (std.mem.eql(u8, kw, "query")) {
                op = .query;
            } else if (std.mem.eql(u8, kw, "mutation")) {
                op = .mutation;
            } else if (std.mem.eql(u8, kw, "subscription")) {
                op = .subscription;
            } else if (std.mem.eql(u8, kw, "fragment")) {
                return self.fail("fragments are not supported");
            } else {
                return self.fail("expected an operation");
            }
            if (self.peek()) |c| {
                if (isNameStart(c)) name = try self.parseName();
            }
            if (self.eat('(')) try self.parseVariableDefs();
        }
        const selection = try self.parseSelectionSet();
        self.skip();
        if (self.i != self.src.len) return self.fail("unexpected text after the operation");
        return .{ .op = op, .name = name, .selection = selection };
    }

    fn parseVariableDefs(self: *Parser) Error!void {
        while (!self.eat(')')) {
            if (self.peek() == null) return self.fail("unterminated variable definitions");
            if (!self.eat('$')) return self.fail("expected a variable name");
            _ = try self.parseName();
            if (!self.eat(':')) return self.fail("expected ':' in a variable definition");
            try self.parseType();
            if (self.eat('=')) _ = try self.parseInput();
        }
    }

    fn parseType(self: *Parser) Error!void {
        if (self.eat('[')) {
            try self.parseType();
            if (!self.eat(']')) return self.fail("expected ']'");
        } else {
            _ = try self.parseName();
        }
        while (self.eat('!')) {}
    }

    fn parseSelectionSet(self: *Parser) Error![]Selection {
        if (!self.eat('{')) return self.fail("expected a selection set");
        var list: std.ArrayList(Selection) = .empty;
        while (!self.eat('}')) {
            if (self.peek() == null) return self.fail("unterminated selection set");
            if (self.peek() == '.') return self.fail("fragments are not supported");
            try list.append(self.arena, try self.parseSelection());
        }
        return try list.toOwnedSlice(self.arena);
    }

    fn parseSelection(self: *Parser) Error!Selection {
        const first = try self.parseName();
        var alias: ?[]const u8 = null;
        var name = first;
        if (self.eat(':')) {
            alias = first;
            name = try self.parseName();
        }
        if (self.eat('@')) return self.fail("directives are not supported");
        var args: []Arg = &.{};
        if (self.eat('(')) args = try self.parseArgs();
        if (self.eat('@')) return self.fail("directives are not supported");
        var selection: []Selection = &.{};
        if (self.peek() == '{') selection = try self.parseSelectionSet();
        return .{ .alias = alias, .name = name, .args = args, .selection = selection };
    }

    fn parseArgs(self: *Parser) Error![]Arg {
        var list: std.ArrayList(Arg) = .empty;
        while (!self.eat(')')) {
            if (self.peek() == null) return self.fail("unterminated argument list");
            const name = try self.parseName();
            if (!self.eat(':')) return self.fail("expected ':' after an argument name");
            const value = try self.parseInput();
            try list.append(self.arena, .{ .name = name, .value = value });
        }
        return try list.toOwnedSlice(self.arena);
    }

    fn parseInput(self: *Parser) Error!Input {
        const c = self.peek() orelse return self.fail("expected a value");
        if (c == '$') {
            self.i += 1;
            return .{ .variable = try self.parseName() };
        }
        if (c == '"') return .{ .string = try self.parseString() };
        if (c == '-' or std.ascii.isDigit(c)) return self.parseNumber();
        if (c == '[') return .{ .list = try self.parseList() };
        if (c == '{') return .{ .object = try self.parseObject() };
        const name = try self.parseName();
        if (std.mem.eql(u8, name, "null")) return .null;
        if (std.mem.eql(u8, name, "true")) return .{ .bool = true };
        if (std.mem.eql(u8, name, "false")) return .{ .bool = false };
        return .{ .enum_name = name };
    }

    fn parseList(self: *Parser) Error![]Input {
        if (!self.eat('[')) return self.fail("expected a list");
        var list: std.ArrayList(Input) = .empty;
        while (!self.eat(']')) {
            if (self.peek() == null) return self.fail("unterminated list");
            try list.append(self.arena, try self.parseInput());
        }
        return try list.toOwnedSlice(self.arena);
    }

    fn parseObject(self: *Parser) Error![]Arg {
        if (!self.eat('{')) return self.fail("expected an object");
        var list: std.ArrayList(Arg) = .empty;
        while (!self.eat('}')) {
            if (self.peek() == null) return self.fail("unterminated object");
            const name = try self.parseName();
            if (!self.eat(':')) return self.fail("expected ':' in an object");
            try list.append(self.arena, .{ .name = name, .value = try self.parseInput() });
        }
        return try list.toOwnedSlice(self.arena);
    }

    fn parseNumber(self: *Parser) Error!Input {
        const start = self.i;
        if (self.src[self.i] == '-') self.i += 1;
        if (self.i >= self.src.len or !std.ascii.isDigit(self.src[self.i])) return self.fail("expected a number");
        while (self.i < self.src.len and std.ascii.isDigit(self.src[self.i])) self.i += 1;
        var is_float = false;
        if (self.i < self.src.len and self.src[self.i] == '.') {
            is_float = true;
            self.i += 1;
            if (self.i >= self.src.len or !std.ascii.isDigit(self.src[self.i])) return self.fail("expected a digit after the decimal point");
            while (self.i < self.src.len and std.ascii.isDigit(self.src[self.i])) self.i += 1;
        }
        if (self.i < self.src.len and (self.src[self.i] == 'e' or self.src[self.i] == 'E')) {
            is_float = true;
            self.i += 1;
            if (self.i < self.src.len and (self.src[self.i] == '+' or self.src[self.i] == '-')) self.i += 1;
            if (self.i >= self.src.len or !std.ascii.isDigit(self.src[self.i])) return self.fail("expected an exponent");
            while (self.i < self.src.len and std.ascii.isDigit(self.src[self.i])) self.i += 1;
        }
        const text = self.src[start..self.i];
        if (is_float) {
            const n = std.fmt.parseFloat(f64, text) catch return self.fail("invalid float");
            return .{ .float = n };
        }
        const n = std.fmt.parseInt(i64, text, 10) catch return self.fail("integer out of range");
        return .{ .int = n };
    }

    fn parseString(self: *Parser) Error![]const u8 {
        if (!self.eat('"')) return self.fail("expected a string");
        if (self.i + 1 < self.src.len and self.src[self.i] == '"' and self.src[self.i + 1] == '"') {
            return self.fail("block strings are not supported");
        }
        const start = self.i;
        var escaped = false;
        while (self.i < self.src.len) {
            const c = self.src[self.i];
            if (c == '"') {
                const raw = self.src[start..self.i];
                self.i += 1;
                if (!escaped) return raw;
                return unescape(self.arena, raw) catch |err| switch (err) {
                    error.Parse => return self.fail("invalid string escape"),
                    error.OutOfMemory => return error.OutOfMemory,
                };
            }
            if (c == '\\') escaped = true;
            if (c == '\n' or c == '\r') return self.fail("unterminated string");
            self.i += 1;
        }
        return self.fail("unterminated string");
    }

    fn parseName(self: *Parser) Error![]const u8 {
        self.skip();
        if (self.i >= self.src.len or !isNameStart(self.src[self.i])) return self.fail("expected a name");
        const start = self.i;
        self.i += 1;
        while (self.i < self.src.len and isNameCont(self.src[self.i])) self.i += 1;
        return self.src[start..self.i];
    }
};

fn unescape(arena: std.mem.Allocator, raw: []const u8) Parser.Error![]u8 {
    const out = try arena.alloc(u8, raw.len);
    var n: usize = 0;
    var i: usize = 0;
    while (i < raw.len) : (i += 1) {
        if (raw[i] != '\\') {
            out[n] = raw[i];
            n += 1;
            continue;
        }
        i += 1;
        if (i >= raw.len) return error.Parse;
        const mapped: u8 = switch (raw[i]) {
            '"' => '"',
            '\\' => '\\',
            '/' => '/',
            'b' => 0x08,
            'f' => 0x0c,
            'n' => '\n',
            'r' => '\r',
            't' => '\t',
            'u' => blk: {
                if (i + 4 >= raw.len) return error.Parse;
                const hex = raw[i + 1 .. i + 5];
                const code = std.fmt.parseInt(u21, hex, 16) catch return error.Parse;
                i += 4;
                if (code > 0x7f) return error.Parse;
                break :blk @intCast(code);
            },
            else => return error.Parse,
        };
        out[n] = mapped;
        n += 1;
    }
    return out[0..n];
}

fn isNameStart(c: u8) bool {
    return c == '_' or std.ascii.isAlphabetic(c);
}

fn isNameCont(c: u8) bool {
    return c == '_' or std.ascii.isAlphanumeric(c);
}

fn testArena() std.heap.ArenaAllocator {
    return std.heap.ArenaAllocator.init(std.testing.allocator);
}

test "parse a field, an alias, and an argument" {
    var arena_state = testArena();
    defer arena_state.deinit();
    const parsed = parse(arena_state.allocator(), "query Book($id: ID!) { hi: book(id: $id) { title } }");
    const doc = switch (parsed) {
        .ok => |doc| doc,
        else => return error.Unexpected,
    };
    try std.testing.expectEqual(OperationType.query, doc.op);
    try std.testing.expectEqualStrings("Book", doc.name.?);
    try std.testing.expectEqualStrings("hi", doc.selection[0].alias.?);
    try std.testing.expectEqualStrings("book", doc.selection[0].name);
    try std.testing.expectEqualStrings("id", doc.selection[0].args[0].name);
    try std.testing.expectEqualStrings("id", doc.selection[0].args[0].value.variable);
    try std.testing.expectEqualStrings("title", doc.selection[0].selection[0].name);
}

test "reject a fragment and a block string" {
    var arena_state = testArena();
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    try std.testing.expectEqualStrings("fragments are not supported", parse(arena, "{ ...Book }").err);
    try std.testing.expectEqualStrings("block strings are not supported", parse(arena, "{ hello(name: \"\"\"x\"\"\") }").err);
}

fn testHello(ctx: *Ctx) ResolverError!Value {
    _ = ctx;
    return .{ .string = "ok" };
}

test "a schema without those roots rejects a mutation and a subscription" {
    var arena_state = testArena();
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const query_type = TypeDef{
        .name = "Query",
        .fields = &.{.{ .name = "hello", .resolve = testHello }},
    };
    const schema = Schema{ .query = "Query", .types = &.{query_type} };
    try std.testing.expectEqualStrings("ok", execute(arena, &schema, "{ hello }", null, null).data.get("hello").?.string);
    try std.testing.expectEqualStrings(
        "The schema has no mutation type.",
        execute(arena, &schema, "mutation { hello }", null, null).request_error,
    );
    try std.testing.expectEqualStrings(
        "The schema has no subscription type.",
        execute(arena, &schema, "subscription { hello }", null, null).request_error,
    );
}

test "parse a mutation and a subscription" {
    var arena_state = testArena();
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const mutation = switch (parse(arena, "mutation Add { addBook(title: \"Dune\") { title } }")) {
        .ok => |doc| doc,
        else => return error.Unexpected,
    };
    try std.testing.expectEqual(OperationType.mutation, mutation.op);
    try std.testing.expectEqualStrings("Add", mutation.name.?);
    const subscription = switch (parse(arena, "subscription { book(id: \"2\") { title } }")) {
        .ok => |doc| doc,
        else => return error.Unexpected,
    };
    try std.testing.expectEqual(OperationType.subscription, subscription.op);
    try std.testing.expectEqualStrings("book", subscription.selection[0].name);
}

test "unescape a string" {
    var arena_state = testArena();
    defer arena_state.deinit();
    const parsed = parse(arena_state.allocator(), "{ hello(name: \"a\\n b\") }");
    const doc = switch (parsed) {
        .ok => |doc| doc,
        else => return error.Unexpected,
    };
    try std.testing.expectEqualStrings("a\n b", doc.selection[0].args[0].value.string);
}
