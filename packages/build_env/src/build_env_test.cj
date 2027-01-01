package build_env

import std.collection.*
import std.env.{getTempDirectory}
import std.fs.*
import std.unittest.*
import std.unittest.testmacro.*

private func envOf(pairs: Array<(String, String)>): BuildEnv {
    BuildEnv(HashMap<String, String>(pairs))
}

@Test
class BuildEnvTest {
    private let env = envOf([
        ("OUT_DIR", "/w/out"),
        ("TARGET", "aarch64-linux-ohos"),
        ("HOST", "x86_64-unknown-linux-gnu"),
        ("NUM_JOBS", "8"),
        ("OPT_LEVEL", "s"),
        ("DEBUG", "true"),
        ("PROFILE", "release"),
        ("CJPM_MANIFEST_DIR", "/w/pkg"),
        ("CJPM_MANIFEST_LINKS", "z"),
        ("CJPM_PKG_NAME", "demo"),
        ("CJPM_PKG_VERSION", "1.2.3"),
        ("CJPM_CJC", "/sdk/bin/cjc"),
        ("CJPM_AR", "/sdk/bin/llvm-ar"),
        ("CJPM_SDK_ROOT", "/sdk"),
        ("CJPM_CFG_TARGET_OS", "ohos"),
        ("CJPM_CFG_TARGET_ARCH", "aarch64"),
        ("CJPM_CFG_TARGET_ENV", ""),
        ("CJPM_CFG_TARGET_FAMILY", "unix"),
        ("CJPM_CFG_TARGET_POINTER_WIDTH", "64"),
        ("CJPM_CFG_UNIX", "1"),
        ("DEP_OPEN_SSL_INCLUDE_DIR", "/ssl/include")
    ])

    @TestCase
    func readsEveryVariable(): Unit {
        @Expect(env.outDir(), Path("/w/out"))
        @Expect(env.target(), "aarch64-linux-ohos")
        @Expect(env.host(), "x86_64-unknown-linux-gnu")
        @Expect(env.numJobs(), 8)
        @Expect(env.optLevel(), "s")
        @Expect(env.isDebug(), true)
        @Expect(env.profile(), "release")
        @Expect(env.manifestDir(), Path("/w/pkg"))
        @Expect(env.manifestLinks(), Some("z"))
        @Expect(env.pkgName(), "demo")
        @Expect(env.pkgVersion(), "1.2.3")
        @Expect(env.cjcPath(), Path("/sdk/bin/cjc"))
        @Expect(env.arPath(), Some(Path("/sdk/bin/llvm-ar")))
        @Expect(env.sdkRoot(), Path("/sdk"))
        @Expect(env.targetOs(), "ohos")
        @Expect(env.targetArch(), "aarch64")
        @Expect(env.targetEnv(), "")
        @Expect(env.targetFamily(), "unix")
        @Expect(env.targetPointerWidth(), 64)
        @Expect(env.isUnix(), true)
        @Expect(env.isWindows(), false)
    }

    @TestCase
    func normalizesDependencyMetadataNames(): Unit {
        @Expect(depVariableName("open-ssl", "include.dir"), "DEP_OPEN_SSL_INCLUDE_DIR")
        @Expect(env.dep("open-ssl", "include_dir"), Some("/ssl/include"))
        @Expect(env.dep("zlib", "root"), None<String>)
    }

    @TestCase
    func rejectsMissingAndMalformedValues(): Unit {
        let empty = envOf([])
        let missingDir = @AssertThrows(empty.outDir())
        @Expect(missingDir is BuildEnvException)
        let missingJobs = @AssertThrows(empty.numJobs())
        @Expect(missingJobs is BuildEnvException)
        @Expect(empty.arPath(), None<Path>)
        @Expect(empty.manifestLinks(), None<String>)
        for (value in ["0", "-2", "many", ""]) {
            let jobs = @AssertThrows(envOf([("NUM_JOBS", value)]).numJobs())
            @Expect(jobs is BuildEnvException)
        }
        let level = @AssertThrows(envOf([("OPT_LEVEL", "4")]).optLevel())
        @Expect(level is BuildEnvException)
        let debug = @AssertThrows(envOf([("DEBUG", "1")]).isDebug())
        @Expect(debug is BuildEnvException)
        let width = @AssertThrows(envOf([("CJPM_CFG_TARGET_POINTER_WIDTH", "16")]).targetPointerWidth())
        @Expect(width is BuildEnvException)
    }
}

@Test
class DirectivesTest {
    private let lines: ArrayList<String>
    private let out: Directives

    init() {
        let buffer = ArrayList<String>()
        lines = buffer
        out = Directives({line: String => buffer.add(line)})
    }

    @TestCase
    func printsEveryDirective(): Unit {
        lines.clear()
        out.rerunIfChanged("src/a.c")
        out.rerunIfChanged(Path("src/b.c"))
        out.rerunIfEnvChanged("CC")
        out.linkLib("m")
        out.linkLib("demo", kind: LinkKind.Static)
        out.linkLib("ssl", kind: LinkKind.Dylib)
        out.linkLib("Security", kind: LinkKind.Framework)
        out.linkSearch("/lib")
        out.linkSearch(Path("/out"), kind: SearchKind.Native)
        out.linkSearch("/deps", kind: SearchKind.Dependency)
        out.linkSearch("/fw", kind: SearchKind.FrameworkDir)
        out.linkSearch("/all", kind: SearchKind.All)
        out.linkArg("-Wl,-z,now")
        out.cjcArg("-O2")
        out.cjcCfg("has_simd")
        out.cjcCfg("backend", value: "native")
        out.cjcEnv("DEMO", "a=b")
        out.metadata("root", "/out")
        out.warning("one\ntwo\r\n")
        out.error("broken")
        @Expect(lines.toArray(), [
            "cjpm::rerun-if-changed=src/a.c",
            "cjpm::rerun-if-changed=src/b.c",
            "cjpm::rerun-if-env-changed=CC",
            "cjpm::link-lib=m",
            "cjpm::link-lib=static=demo",
            "cjpm::link-lib=dylib=ssl",
            "cjpm::link-lib=framework=Security",
            "cjpm::link-search=/lib",
            "cjpm::link-search=native=/out",
            "cjpm::link-search=dependency=/deps",
            "cjpm::link-search=framework=/fw",
            "cjpm::link-search=all=/all",
            "cjpm::link-arg=-Wl,-z,now",
            "cjpm::cjc-arg=-O2",
            "cjpm::cjc-cfg=has_simd",
            "cjpm::cjc-cfg=backend=native",
            "cjpm::cjc-env=DEMO=a=b",
            "cjpm::metadata=root=/out",
            "cjpm::warning=one",
            "cjpm::warning=two",
            "cjpm::error=broken"
        ])
    }

    @TestCase
    func rejectsValuesThatWouldBreakTheProtocol(): Unit {
        lines.clear()
        let _ = @ExpectThrows[IllegalArgumentException](out.linkArg("-a\ncjpm::error=x"))
        let _ = @ExpectThrows[IllegalArgumentException](out.linkLib(""))
        let _ = @ExpectThrows[IllegalArgumentException](out.metadata("a=b", "c"))
        let _ = @ExpectThrows[IllegalArgumentException](out.cjcEnv("", "c"))
        let _ = @ExpectThrows[IllegalArgumentException](out.cjCfg("foo\nbar"))
        @Expect(lines.size, 0)
    }
}

@Test
class TargetInfoTest {
    @TestCase[row in [
        ("x86_64-unknown-linux-gnu", "x86_64", "linux", "gnu", "unix", 64),
        ("aarch64-apple-darwin", "aarch64", "macos", "", "unix", 64),
        ("arm64-apple-ios11-simulator", "aarch64", "ios", "sim", "unix", 64),
        ("x86_64-w64-mingw32", "x86_64", "windows", "mingw", "windows", 64),
        ("x86_64-pc-windows-gnu", "x86_64", "windows", "mingw", "windows", 64),
        ("x86_64-pc-windows-msvc", "x86_64", "windows", "msvc", "windows", 64),
        ("aarch64-linux-android31", "aarch64", "android", "", "unix", 64),
        ("armv7a-linux-androideabi21", "arm", "android", "", "unix", 32),
        ("aarch64-unknown-linux-ohos", "aarch64", "ohos", "", "unix", 64),
        ("i686-linux-musl", "x86", "linux", "musl", "unix", 32),
        ("wasm32-unknown-wasi", "wasm32", "wasi", "", "wasm", 32),
        ("wasm32-wasip2", "wasm32", "wasi", "", "wasm", 32),
        ("wasm32-js", "wasm32", "none", "", "wasm", 32)
    ]]
    func parsesTriples(row: (String, String, String, String, String, Int64)): Unit {
        let info = TargetInfo(row[0])
        @Expect(info.arch, row[1])
        @Expect(info.os, row[2])
        @Expect(info.env, row[3])
        @Expect(info.family, row[4])
        @Expect(info.pointerWidth, row[5])
    }

    @TestCase
    func extractsOsVersion(): Unit {
        @Expect(TargetInfo("aarch64-linux-android31").osVersion, Some("31"))
        @Expect(TargetInfo("armv7a-linux-androideabi21").osVersion, Some("21"))
        @Expect(TargetInfo("aarch64-linux-android").osVersion, None<String>)
        @Expect(TargetInfo("x86_64-unknown-linux-gnu").osVersion, None<String>)
    }
}

@Test
class TargetVariablesTest {
    @TestCase
    func prefersTheMostSpecificName(): Unit {
        let pairs = ArrayList<(String, String)>([("CC", "plain")])
        func lookup(target: String): ?String {
            TargetVariables(envOf(pairs.toArray()), target, "x86_64-unknown-linux-gnu").targeted("CC")
        }
        @Expect(lookup("aarch64-linux-gnu"), Some("plain"))
        pairs.add(("TARGET_CC", "cross"))
        pairs.add(("HOST_CC", "native"))
        @Expect(lookup("aarch64-linux-gnu"), Some("cross"))
        @Expect(lookup("x86_64-unknown-linux-gnu"), Some("native"))
        pairs.add(("CC_aarch64_linux_gnu", "underscore"))
        @Expect(lookup("aarch64-linux-gnu"), Some("underscore"))
        pairs.add(("CC_aarch64-linux-gnu", "exact"))
        @Expect(lookup("aarch64-linux-gnu"), Some("exact"))
    }

    @TestCase
    func recordsConsultedNamesOnce(): Unit {
        let variables = TargetVariables(envOf([]), "x86_64-w64-mingw32", "x86_64-linux-gnu")
        variables.targeted("AR")
        variables.targeted("AR")
        @Expect(variables.consulted,
            ["AR_x86_64-w64-mingw32", "AR_x86_64_w64_mingw32", "TARGET_AR", "AR"])
    }

    @TestCase
    func separatesTargetAbis(): Unit {
        let env = envOf([("HOST_CC", "native"), ("TARGET_CC", "cross")])
        let x32 = "x86_64-unknown-linux-gnux32"
        let host = "x86_64-unknown-linux-gnu"
        @Expect(TargetInfo(x32).env, "gnu")
        @Expect(TargetInfo(x32).abi, "gnux32")
        for ((target, native) in [(x32, host), (host, x32), ("armeb-linux-gnu", "arm-linux-gnu"),
            ("arm-linux-gnueabihf", "arm-linux-gnueabi")]) {
            let variables = TargetVariables(env, target, native)
            @Expect(!variables.target.isEquivalent(variables.host))
            @Expect(variables.isCross)
            @Expect(variables.targeted("CC"), Some("cross"))
        }
        @Expect(TargetVariables(env, x32, "x86_64-linux-gnux32").targeted("CC"), Some("native"))
    }

    @TestCase
    func treatsEquivalentTriplesAsNative(): Unit {
        @Expect(TargetVariables(envOf([]), "x86_64-pc-linux-gnu", "x86_64-unknown-linux-gnu").isCross, false)
        @Expect(TargetVariables(envOf([]), "x86_64-linux-musl", "x86_64-unknown-linux-gnu").isCross, true)
    }
}

@Test
class CommandTest {
    @TestCase
    func findsOnlyExecutableFiles(): Unit {
        let dir = Directory.createTemp(getTempDirectory())
        let tool = dir.join("tool")
        File.writeTo(tool, "#!/bin/sh\necho out\necho err >&2\nexit 3\n".toArray())
        FileInfo(tool).setExecutable(false)
        @Expect(findExecutable("tool", searchPath: dir.toString()), None<Path>)
        FileInfo(tool).setExecutable(true)
        @Expect(findExecutable("tool", searchPath: "/nonexistent:${dir}"), Some(tool))
        @Expect(findExecutable(tool.toString(), searchPath: ""), Some(tool))
        @Expect(findExecutable(dir.toString()), None<Path>)

        let output = runCommand(tool.toString(), [])
        @Expect(output.exitCode, 3)
        @Expect(output.success, false)
        @Expect(output.stdout, "out\n")
        @Expect(output.stderr, "err\n")
        remove(dir, recursive: true)
    }

    @TestCase
    func addsVariablesToTheInheritedEnvironment(): Unit {
        let output = runCommand("/bin/sh", ["-c", "test -n \"$PATH\" && echo $BUILD_ENV_PROBE"],
            environment: HashMap<String, String>([("BUILD_ENV_PROBE", "yes")]))
        @Expect(output.stdout, "yes\n")
    }

    @TestCase
    func quotesArgumentsForDisplay(): Unit {
        @Expect(describeCommand("cc", ["-DX=\"a b\"", "-c", ""]), "cc \"-DX=\\\"a b\\\"\" -c \"\"")
    }

    @TestCase
    func prefersTheExplicitTargetAndToolVariables(): Unit {
        let variables = HashMap<String, String>([("TARGET", "x86_64-unknown-linux-gnu"), ("CJC", "/opt/cjc")])
        let env = BuildEnv(variables)
        @Expect(env.cjpmTarget(), None<String>)
        @Expect(env.effectiveTarget(), "x86_64-unknown-linux-gnu")
        @Expect(env.cjcPath(), Path("/opt/cjc"))
        @Expect(env.cjpmPath(), None<Path>)
        @Expect(env.targetEndian(), "little")
        variables["CJPM_TARGET"] = "s390x-unknown-linux-gnu"
        variables["CJPM_CJC"] = "/sdk/cjc"
        variables["CJPM"] = "/sdk/cjpm"
        @Expect(env.effectiveTarget(), "s390x-unknown-linux-gnu")
        @Expect(env.cjcPath(), Path("/sdk/cjc"))
        @Expect(env.cjpmPath(), Some(Path("/sdk/cjpm")))
        @Expect(env.targetEndian(), "big")
        variables["CJPM_CFG_TARGET_ENDIAN"] = "little"
        @Expect(env.targetEndian(), "little")
    }

    @TestCase
    func reportsTheMissingCompilerByItsContractName(): Unit {
        let missing = @AssertThrows(BuildEnv(HashMap<String, String>()).cjcPath())
        @Expect(missing.message.contains("CJPM_CJC"))
    }

    @TestCase
    func derivesPointerWidthAndEndianness(): Unit {
        for ((triple, width, endian) in [
            ("x86_64-unknown-linux-gnu", 64, "little"),
            ("x86_64-unknown-linux-gnux32", 32, "little"),
            ("i686-w64-mingw32", 32, "little"),
            ("armeb-none-eabi", 32, "big"),
            ("aarch64_be-unknown-linux-gnu", 64, "big"),
            ("riscv32imac-unknown-none-elf", 32, "little"),
            ("riscv64gc-unknown-linux-gnu", 64, "little"),
            ("mips-unknown-linux-gnu", 32, "big"),
            ("mips64el-unknown-linux-gnuabi64", 64, "little"),
            ("powerpc-unknown-linux-gnu", 32, "big"),
            ("powerpc64le-unknown-linux-gnu", 64, "little"),
            ("wasm32-wasip1", 32, "little")
        ]) {
            let info = TargetInfo(triple)
            @Expect((triple, info.pointerWidth) == (triple, width))
            @Expect((triple, info.endian) == (triple, endian))
        }
    }

    @TestCase
    func comparesTriplesWithoutVendorOrVersion(): Unit {
        @Expect(TargetInfo("x86_64-linux-gnu").isEquivalent(TargetInfo("x86_64-unknown-linux-gnu")))
        @Expect(TargetInfo("arm64-apple-macosx14").isEquivalent(TargetInfo("aarch64-apple-darwin")))
        @Expect(!TargetInfo("x86_64-unknown-linux-musl").isEquivalent(TargetInfo("x86_64-unknown-linux-gnu")))
    }
}
