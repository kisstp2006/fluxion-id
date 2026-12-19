// SPDX-License-Identifier: MIT OR Apache-2.0

const std = @import("std");
const Platform = @import("Tools/platform.zig").Platform;

pub fn build(b: *std.Build) void {
    const target = Platform.target(b);
    const platform = Platform.init(b, target);
    const optimize = b.standardOptimizeOption(.{});

    // The importable module. Consumers do:
    //   const ids = @import("fluxion_id");
    const mod = b.addModule("fluxion_id", library(b, target, optimize));
    addLibrarySources(b, mod, target, optimize);

    const api_tests = b.createModule(.{ .root_source_file = b.path("tests/zig_api.zig"), .target = target, .optimize = optimize, .imports = &.{.{ .name = "fluxion_id", .module = mod }} });
    // zig build test
    const tests = b.addTest(.{
        .name = "fluxion-id-tests",
        .root_module = api_tests,
    });
    platform.apply(b, tests, false);
    const run_tests = b.addRunArtifact(tests);
    const zig_bins = b.step("test-zig-bin", "Compile Zig API tests without running");
    zig_bins.dependOn(&b.addInstallArtifact(tests, .{ .dest_dir = .{ .override = .{ .custom = "test" } } }).step);
    const test_step = b.step("test", "Run the library test suite");
    test_step.dependOn(&run_tests.step);

    const compatibility = b.createModule(.{ .root_source_file = b.path("tests/zig_compat.zig"), .target = target, .optimize = optimize, .imports = &.{.{ .name = "fluxion_id", .module = mod }} });

    compatibility.addAnonymousImport("legacy_ids.bin", .{ .root_source_file = b.path("Data/UnitTests/Ids/legacy_ids.bin") });
    const compat_tests = b.addTest(.{ .name = "id-compat-tests", .root_module = compatibility });
    platform.apply(b, compat_tests, false);
    zig_bins.dependOn(&b.addInstallArtifact(compat_tests, .{ .dest_dir = .{ .override = .{ .custom = "test" } } }).step);
    test_step.dependOn(&b.addRunArtifact(compat_tests).step);
    addNative(b, target, optimize, test_step, platform);

    // zig build bench [-- --out id.json]: minting, parsing, printing and
    // handle tables timed, from a fixed seed. Always optimised, the C core
    // included: a debug build's timings say nothing.
    const bench_optimize: std.lang.Optimize = if (optimize == .debug) .fast else optimize;
    const bench_lib = b.createModule(library(b, target, bench_optimize));
    addLibrarySources(b, bench_lib, target, bench_optimize);
    const bench = b.addExecutable(.{ .name = "fluxion-id-bench", .root_module = b.createModule(.{
        .root_source_file = b.path("Tools/Bench/bench.zig"),
        .target = target,
        .optimize = bench_optimize,
        .imports = &.{.{ .name = "fluxion_id", .module = bench_lib }},
    }) });
    platform.apply(b, bench, false);
    const run_bench = b.addRunArtifact(bench);
    run_bench.addPassthruArgs();
    b.step("bench", "Time minting, parsing and resolving ids").dependOn(&run_bench.step);

    // The library as a browser build has it, built and never run: see
    // tests/wasm_check.zig.
    const wasm = b.resolveTargetQuery(.{ .cpu_arch = .wasm32, .os_tag = .freestanding });
    const wasm_mod = b.createModule(library(b, wasm, .small));
    addLibrarySources(b, wasm_mod, wasm, .small);
    const wasm_check = b.addExecutable(.{ .name = "fluxion-id-wasm-check", .root_module = b.createModule(.{
        .root_source_file = b.path("tests/wasm_check.zig"),
        .target = wasm,
        .optimize = .small,
        .imports = &.{.{ .name = "fluxion_id", .module = wasm_mod }},
    }) });
    wasm_check.entry = .disabled;
    wasm_check.rdynamic = true;
    // Linked, not only compiled: what has nothing to link against is the point.
    _ = wasm_check.getEmittedBin();
    test_step.dependOn(&wasm_check.step);
}

/// The importable module's options: the C library under it wherever there is
/// one, and none on wasm32-freestanding - a browser build - where the
/// compiler's own runtime has all the C asks for.
fn library(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize) std.Build.Module.CreateOptions {
    return .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = target.result.os.tag != .freestanding,
    };
}
/// The library's C API as Zig sees it: its header translated, which is what
/// `@cImport` of it was before Zig took that builtin away.
fn cApi(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize) *std.Build.Module {
    const freestanding = target.result.os.tag == .freestanding;
    const translate = b.addTranslateC(.{
        .root_source_file = b.path("Code/Foundation/Ids/fluxion_id.h"),
        .target = target,
        .optimize = optimize,
        .link_libc = !freestanding,
    });
    translate.addIncludePath(b.path("Code/Foundation/Ids"));
    useFoundation(b, translate);
    if (freestanding) translate.addIncludePath(b.dependency("fluxion_foundation", .{}).path("Code/Foundation/Basics/freestanding"));
    return translate.createModule();
}

fn addLibrarySources(b: *std.Build, mod: *std.Build.Module, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize) void {
    mod.addImport("c", cApi(b, target, optimize));
    mod.addIncludePath(b.path("Code/Foundation/Ids"));
    useFoundation(b, mod);
    if (target.result.os.tag == .freestanding) mod.addIncludePath(b.dependency("fluxion_foundation", .{}).path("Code/Foundation/Basics/freestanding"));
    mod.addCSourceFile(.{ .file = b.path("Code/Foundation/Ids/Implementation/fluxion_id.c"), .flags = coreFlags(optimize, false) });
}
/// The C core's compiler flags. A debug build still gets the core optimised:
/// the engine runs debug builds in the editor. Zig puts these flags after its
/// own -O0, so -O2 wins; debug info and the sanitizer stay as the mode has them.
fn coreFlags(optimize: std.lang.Optimize, shared: bool) []const []const u8 {
    const debug = optimize == .debug;
    if (shared) return if (debug)
        &.{ "-std=c11", "-Wall", "-Wextra", "-Werror", "-DFX_ID_SHARED", "-DFX_ID_BUILD", "-O2" }
    else
        &.{ "-std=c11", "-Wall", "-Wextra", "-Werror", "-DFX_ID_SHARED", "-DFX_ID_BUILD" };
    return if (debug) &.{ "-std=c11", "-Wall", "-Wextra", "-Werror", "-O2" } else &.{ "-std=c11", "-Wall", "-Wextra", "-Werror" };
}
/// The C core on its own. The static library needs nothing from the C library
/// but memcpy and its kin, which the program it is linked into supplies, so it
/// is built without one: a consumer's C library settings (the Android NDK's
/// libc file) do not reach a dependency's own library, and with no C library
/// to find there is nothing for them to miss.
fn module(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize, shared: bool) *std.Build.Module {
    const libc = shared or target.result.cpu.arch.isWasm();
    // A debug build's sanitizer traps rather than calling its runtime, which
    // only Zig's linker supplies (a C3 or C program links this one).
    const m = b.createModule(.{ .target = target, .optimize = optimize, .link_libc = libc, .pic = true, .sanitize_c = if (!libc and optimize == .debug) .trap else null });
    m.addIncludePath(b.path("Code/Foundation/Ids"));
    useFoundation(b, m);
    if (!libc) m.addIncludePath(b.dependency("fluxion_foundation", .{}).path("Code/Foundation/Basics/freestanding"));
    m.addCSourceFile(.{ .file = b.path("Code/Foundation/Ids/Implementation/fluxion_id.c"), .flags = coreFlags(optimize, shared) });

    return m;
}
fn addNative(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize, all: *std.Build.Step, platform: Platform) void {
    const wasm = target.result.cpu.arch.isWasm();
    const static = b.addLibrary(.{ .name = "fluxion_id_static", .linkage = .static, .root_module = module(b, target, optimize, false) });
    platform.apply(b, static, false);
    const binary = if (wasm) b.addExecutable(.{ .name = "fluxion_id", .root_module = module(b, target, optimize, false) }) else b.addLibrary(.{ .name = "fluxion_id", .linkage = .dynamic, .root_module = module(b, target, optimize, true) });
    if (wasm) {
        binary.entry = .disabled;
        binary.rdynamic = false;
        binary.export_memory = true;
        var symbols: std.ArrayList([]const u8) = .empty;
        var lines = std.mem.splitScalar(u8, @embedFile("Code/Foundation/Ids/fluxion_id.h"), '\n');
        while (lines.next()) |line| {
            // Only the declared API: an inline function is the caller's own,
            // with nothing to export.
            if (!std.mem.startsWith(u8, std.mem.trimStart(u8, line, " "), "FX_ID_API ")) continue;
            if (std.mem.find(u8, line, " fx_id_")) |start| {
                if (std.mem.findScalarPos(u8, line, start, '(')) |end| symbols.append(b.allocator, line[start + 1 .. end]) catch @panic("out of memory");
            }
        }
        symbols.appendSlice(b.allocator, &.{ "fx_id_web_alloc", "fx_id_web_free", "fx_id_web_uuid_random", "fx_id_web_uuid_sortable", "fx_id_web_clock_next" }) catch @panic("out of memory");
        binary.root_module.export_symbol_names = symbols.toOwnedSlice(b.allocator) catch @panic("out of memory");
        binary.root_module.addCSourceFile(.{ .file = b.path("Code/Foundation/Ids/Platform/Web/web.c"), .flags = &.{"-std=c11"} });
    }
    platform.apply(b, binary, false);
    binary.installHeader(b.path("Code/Foundation/Ids/fluxion_id.h"), "fluxion_id.h");
    binary.installHeader(b.dependency("fluxion_foundation", .{}).path("Code/Foundation/Basics/fluxion_basics.h"), "fluxion_basics.h");
    binary.installHeader(b.path("Code/Foundation/Ids/fluxion_id.hpp"), "fluxion_id.hpp");
    const install = b.addInstallArtifact(binary, .{});
    const install_static = b.addInstallArtifact(static, .{});
    const native = b.step("native", "Build native libraries or a WebAssembly module and static archive");
    native.dependOn(&install.step);
    native.dependOn(&install_static.step);
    @import("Tools/platform.zig").installRuntime(b, binary, native);
    b.getInstallStep().dependOn(&install.step);
    b.getInstallStep().dependOn(&install_static.step);
    if (wasm) {
        const js = b.addInstallFile(b.path("web/fluxion_id.mjs"), "web/fluxion_id.mjs");
        native.dependOn(&js.step);
        b.getInstallStep().dependOn(&js.step);
    }
    const tests = b.step("test-native", "Run C and C++ integration tests");
    all.dependOn(tests);
    const bins = b.step("test-native-bin", "Compile native tests without running");
    for ([_][]const u8{ "native_c.c", "native_cpp.cpp" }, 0..) |file, i| {
        if (wasm and i == 1) continue;
        const m = b.createModule(.{ .target = target, .optimize = optimize, .link_libc = true, .link_libcpp = i == 1 });
        m.addIncludePath(b.path("Code/Foundation/Ids"));
        useFoundation(b, m);
        m.addCSourceFile(.{ .file = b.path(b.fmt("UnitTests/FoundationTest/Ids/{s}", .{file})), .flags = if (i == 0) &.{ "-std=c11", "-Wall", "-Wextra", "-Werror" } else &.{ "-std=c++20", "-Wall", "-Wextra", "-Werror" } });
        m.linkLibrary(static);

        const exe = b.addExecutable(.{ .name = if (i == 0) "id-c-tests" else "id-cpp-tests", .root_module = m });
        platform.apply(b, exe, i == 1);
        const run = b.addRunArtifact(exe);
        run.setCwd(b.path(""));
        tests.dependOn(&run.step);
        bins.dependOn(&b.addInstallArtifact(exe, .{ .dest_dir = .{ .override = .{ .custom = "test" } } }).step);
    }
    const dotnet = b.option([]const u8, "dotnet", "Path to .NET SDK") orelse "dotnet";
    const python = b.option([]const u8, "python", "Python executable for browser compiler discovery") orelse "python3";
    const emcc = b.option([]const u8, "emcc", "Emscripten compiler (defaults to PATH or the .NET wasm-tools workload)");
    const browser = b.addSystemCommand(&.{python});
    browser.addFileArg2(b.path("Tools/build_browser.py"), .{});
    browser.addArgs(&.{ "--dotnet", dotnet });
    if (emcc) |path| browser.addArgs(&.{ "--emcc", path });
    browser.addArg("--source");
    browser.addFileArg2(b.path("Code/Foundation/Ids/Implementation/fluxion_id.c"), .{});
    browser.addArg("--include");
    browser.addDirectoryArg2(b.path("Code/Foundation/Ids"), .{});
    browser.addArg("--include");
    browser.addDirectoryArg2(b.dependency("fluxion_foundation", .{}).path("Code/Foundation/Basics"), .{});
    browser.addArg("--output");
    browser.addFileInput(b.path("Code/Foundation/Ids/fluxion_id.h"));
    const browser_object = browser.addOutputFileArg2("fluxion_id.o", .{});
    b.step("browser-native", "Build the C object for .NET browser-wasm with Emscripten, driven by Zig").dependOn(&b.addInstallFile(browser_object, "browser-wasm/fluxion_id.o").step);
    const cpp = b.addSystemCommand(&.{python});
    cpp.addFileArg2(b.path("Tools/build_browser.py"), .{});
    cpp.addArgs(&.{ "--dotnet", dotnet });
    if (emcc) |path| cpp.addArgs(&.{ "--emcc", path });
    cpp.addArg("--source");
    cpp.addFileArg2(b.path("Code/Foundation/Ids/Implementation/fluxion_id.c"), .{});
    cpp.addArg("--include");
    cpp.addDirectoryArg2(b.path("Code/Foundation/Ids"), .{});
    cpp.addArg("--include");
    cpp.addDirectoryArg2(b.dependency("fluxion_foundation", .{}).path("Code/Foundation/Basics"), .{});
    cpp.addArg("--include");
    cpp.addDirectoryArg2(b.dependency("fluxion_foundation", .{}).path("Code/Foundation/Testing"), .{});
    cpp.addArg("--cpp-test");
    cpp.addFileArg2(b.path("UnitTests/FoundationTest/Ids/native_cpp.cpp"), .{});
    cpp.addArg("--output");
    cpp.addFileInput(b.path("Code/Foundation/Ids/fluxion_id.h"));
    cpp.addFileInput(b.path("Code/Foundation/Ids/fluxion_id.hpp"));
    const cpp_js = cpp.addOutputFileArg2("id-cpp-web.mjs", .{});
    const node = b.option([]const u8, "node", "Node executable for WebAssembly tests") orelse "node";
    const cpp_run = b.addSystemCommand(&.{node});
    cpp_run.addFileArg2(b.path("UnitTests/FoundationTest/Ids/run_cpp_web.mjs"), .{});
    cpp_run.addFileArg2(cpp_js, .{});
    b.step("test-browser-cpp", "Run C++ WebAssembly tests in Node").dependOn(&cpp_run.step);
    const web_test = b.step("test-web", "Run the standalone browser-compatible WebAssembly API tests");
    if (wasm) {
        const run = b.addSystemCommand(&.{node});
        run.addFileArg2(b.path("UnitTests/FoundationTest/Ids/web.mjs"), .{});
        run.addFileArg2(binary.getEmittedBin(), .{});
        web_test.dependOn(&run.step);
    } else web_test.dependOn(&b.addFail("test-web requires -Dtarget=wasm32-wasi").step);

    const web_bins = b.step("test-browser-bin", "Build C++ tests for a browser or Node WebAssembly runtime");
    web_bins.dependOn(&b.addInstallFile(cpp_js, "test/id-cpp-web.mjs").step);
    web_bins.dependOn(&b.addInstallFile(cpp_js.dirname().path(b, "id-cpp-web.wasm"), "test/id-cpp-web.wasm").step);
    const managed = b.addSystemCommand(&.{ dotnet, "run", "--project" });
    managed.addFileArg2(b.path("UnitTests/FoundationTest/Ids/Fluxion.Id.Tests/Fluxion.Id.Tests.csproj"), .{});
    managed.addArgs(&.{ "--configuration", "Release" });
    managed.addDirectoryArg2(.{ .relative = .{ .base = if (target.result.os.tag == .windows) .install_bin else .install_lib } }, .{ .prefix = "--property:FluxionIdNativeDir=", .make_absolute = true });
    managed.step.dependOn(&install.step);
    b.step("test-managed", "Run C# integration tests (.NET 10)").dependOn(&managed.step);

    // zig build test-c3: the C3 module's tests, linked against the static
    // library. c3c is looked for on PATH unless -Dc3c says where.
    const c3c = b.option([]const u8, "c3c", "Path to the C3 compiler (c3c)") orelse "c3c";
    const c3 = b.addSystemCommand(&.{ c3c, "compile-test", "--test-quiet" });
    c3.addFileArg2(b.path("Code/Foundation/Ids/C3/fluxion_id.c3"), .{ .make_absolute = true });
    c3.addFileArg2(b.path("UnitTests/FoundationTest/Ids/id_test.c3"), .{ .make_absolute = true });
    c3.addArg("-l");
    c3.addFileArg2(static.getEmittedBin(), .{ .make_absolute = true });
    c3.addArg("--obj-out");
    _ = c3.addOutputDirectoryArg2("c3-obj", .{ .make_absolute = true });
    c3.addArg("-o");
    _ = c3.addOutputFileArg2("fluxion-id-c3-tests", .{ .make_absolute = true });
    // c3c leaves a build/ directory wherever it runs; somewhere that is not
    // the source tree.
    const c3_scratch = b.addWriteFiles();
    _ = c3_scratch.add("README", "c3c working directory");
    c3.setCwd(c3_scratch.getDirectory());
    b.step("test-c3", "Build the static library and run the C3 module's tests against it").dependOn(&c3.step);
}

/// The Fluxion Foundation's headers: fluxion_basics.h, which the C header
/// includes, and fluxion_test.h, which the C tests do.
fn useFoundation(b: *std.Build, m: anytype) void {
    const foundation = b.dependency("fluxion_foundation", .{});
    m.addIncludePath(foundation.path("Code/Foundation/Basics"));
    m.addIncludePath(foundation.path("Code/Foundation/Testing"));
}
