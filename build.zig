const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const bolt_dep = b.dependency("bolt", .{
        .target = target,
        .optimize = optimize,
    });

    const mod = b.addModule("graphql_server", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    mod.addImport("bolt", bolt_dep.module("bolt"));

    const tests = b.addTest(.{ .root_module = mod });
    const run_tests = b.addRunArtifact(tests);
    const load_tests = b.addTest(.{
        .root_module = b.createModule(.{
            .root_source_file = b.path("bench/load.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    const test_step = b.step("test", "Run parser, schema, HTTP, and benchmark-client tests");
    test_step.dependOn(&run_tests.step);
    test_step.dependOn(&b.addRunArtifact(load_tests).step);

    const exe = b.addExecutable(.{
        .name = "graphql-server",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "bolt", .module = bolt_dep.module("bolt") },
            },
        }),
    });
    b.installArtifact(exe);

    const run_cmd = b.addRunArtifact(exe);
    run_cmd.step.dependOn(b.getInstallStep());
    if (b.args) |args| run_cmd.addArgs(args);
    const run_step = b.step("run", "Serve GraphQL on 127.0.0.1:8090");
    run_step.dependOn(&run_cmd.step);

    const example_mod = b.createModule(.{
        .root_source_file = b.path("examples/library/main.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "graphql_server", .module = mod },
        },
    });
    const example = b.addExecutable(.{ .name = "library", .root_module = example_mod });
    b.installArtifact(example);
    const example_step = b.step("example", "Serve examples/library on 127.0.0.1:8090");
    example_step.dependOn(&b.addRunArtifact(example).step);
    const example_tests = b.addTest(.{
        .root_module = b.createModule(.{
            .root_source_file = b.path("examples/library/schema.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "graphql_server", .module = mod },
            },
        }),
    });
    test_step.dependOn(&b.addRunArtifact(example_tests).step);

    const load = b.addExecutable(.{
        .name = "gql-bench",
        .root_module = b.createModule(.{
            .root_source_file = b.path("bench/load.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    const install_load = b.addInstallArtifact(load, .{});
    const load_step = b.step("load", "Build the GraphQL benchmark client");
    load_step.dependOn(&install_load.step);
}
