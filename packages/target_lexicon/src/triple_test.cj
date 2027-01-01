package target_lexicon

import std.unittest.*
import std.unittest.testmacro.*

@Test
func linuxHost() {
    let t = Triple.parse("x86_64-unknown-linux-gnu").getOrThrow()
    @Expect(t.arch, Arch.X86_64)
    @Expect(t.vendor, Vendor.Unknown)
    @Expect(t.os, OperatingSystem.Linux)
    @Expect(t.environment, Environment.Gnu)
    @Expect(t.binaryFormat, BinaryFormat.Elf)
    @Expect(t.pointerWidth(), 64)
    @Expect(t.isUnix() && !t.isWindows() && !t.isDarwin() && !t.isWasm())
    @Expect(t.exeSuffix(), "")
    @Expect(t.dylibPrefix(), "lib")
    @Expect(t.dylibSuffix(), ".so")
    @Expect(t.staticlibSuffix(), ".a")
    @Expect(t.cangjieTargetDir(), "linux_x86_64_cjnative")
}

@Test
func applePlatforms() {
    for (s in ["aarch64-apple-darwin", "x86_64-apple-macosx13.1", "arm64-apple-ios15.2-simulator"]) {
        let t = parse(s).getOrThrow()
        @Expect(t.toString(), s)
        @Expect(t.vendor, Vendor.Apple)
        @Expect(t.binaryFormat, BinaryFormat.MachO)
        @Expect(t.isUnix() && t.isDarwin())
        @Expect(t.dylibSuffix(), ".dylib")
    }
    @Expect(parse("aarch64-apple-darwin").getOrThrow().cangjieTargetDir(), "darwin_aarch64_cjnative")
    @Expect(parse("aarch64-apple-ios-sim").getOrThrow().cangjieTargetDir(), "ios_simulator_aarch64_cjnative")
}

@Test
func windowsToolchains() {
    let t = parse("x86_64-w64-mingw32").getOrThrow()
    @Expect(t.vendor, Vendor.W64)
    @Expect(t.environment, Environment.Mingw)
    @Expect(t.binaryFormat, BinaryFormat.Coff)
    @Expect(t.isWindows() && !t.isUnix())
    @Expect(t.exeSuffix(), ".exe")
    @Expect(t.dylibPrefix(), "")
    @Expect(t.dylibSuffix(), ".dll")
    @Expect(t.staticlibSuffix(), ".a")
    @Expect(t.cangjieTargetDir(), "windows_x86_64_cjnative")
    @Expect(parse("x86_64-pc-windows-msvc").getOrThrow().staticlibSuffix(), ".lib")
    @Expect(parse("i686-pc-windows-gnu").getOrThrow().pointerWidth(), 32)
}

@Test
func linuxAbis() {
    for ((s, dir) in [("aarch64-linux-android", "linux_android_aarch64"),
        ("aarch64-unknown-linux-android31", "linux_android_aarch64"),
        ("arm-linux-androideabi21", "linux_android21_arm"), ("aarch64-unknown-linux-ohos", "linux_ohos_aarch64"),
        ("x86_64-linux-musl", "linux_musl_x86_64")]) {
        let t = parse(s).getOrThrow()
        @Expect(t.toString(), s)
        @Expect(t.cangjieTargetDir(), dir + "_cjnative")
        @Expect(t.isUnix())
    }
    @Expect(parse("aarch64-linux-android").getOrThrow().environment, Environment.Android)
    @Expect(parse("armv7-unknown-linux-gnueabihf").getOrThrow().pointerWidth(), 32)
    @Expect(parse("x86_64-unknown-linux-gnux32").getOrThrow().pointerWidth(), 32)
}

@Test
func wasmVariants() {
    for (os in ["wasi", "wasip1", "wasip2", "wasip3", "js"]) {
        for (prefix in ["wasm32-", "wasm32-unknown-"]) {
            let t = parse(prefix + os).getOrThrow()
            @Expect(t.toString(), prefix + os)
            @Expect(t.isWasm() && !t.isUnix() && !t.isWindows())
            @Expect(t.pointerWidth(), 32)
            @Expect(t.exeSuffix(), ".wasm")
            @Expect(t.binaryFormat, BinaryFormat.Wasm)
            let name = if (os == "wasip1") {
                "wasi"
            } else {
                os
            }
            @Expect(t.cangjieTargetDir(), "wasm32_" + name + "_cjnative")
        }
    }
    @Expect(parse("wasm64-unknown-unknown").getOrThrow().pointerWidth(), 64)
}

@Test
func explicitFormats() {
    let t = parse("thumbv7em-none-eabihf-elf").getOrThrow()
    @Expect(t.binaryFormat, BinaryFormat.Elf)
    @Expect(t.pointerWidth(), 32)
    @Expect(!t.isUnix())
    @Expect(parse("riscv64gc-unknown-none-elf").getOrThrow().arch, Arch.Riscv64)
    @Expect(parse("x86_64-unknown-unknown-gnu-coff").getOrThrow().binaryFormat, BinaryFormat.Coff)
}

@Test
func malformedTriples() {
    for (bad in ["", "x86_64", "-linux", "x86_64--linux", "aarch64-apple-ios.", "x86_64-linux-",
        "aarch64-linux-androidQ", "bogus-linux", "x86_64-pc-nope", "x86_64-pc-linux-gnu-elf-extra", "wasm32-wasip4",
        "x86_64-linux-gnu-bad", "aarch64-linux-gnu-musl"]) {
        @Expect(parse(bad).isNone())
    }
}
