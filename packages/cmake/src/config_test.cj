package cmake

import build_env.*
import cc.*
import fs_glob.*
import std.collection.*
import std.env.{getTempDirectory, getVariable}
import std.fs.*
import std.unittest.*
import std.unittest.testmacro.*

private const LINUX: String = "x86_64-unknown-linux-gnu"

@Test
class ConfigTest {
    private var root = Path(".")
    private var variables = HashMap<String, String>()
    private let lines = ArrayList<String>()

    @BeforeEach
    func setUp(): Unit {
        root = canonicalize(Directory.createTemp(getTempDirectory()))
        lines.clear()
        variables = HashMap<String, String>([
            ("PATH", getVariable("PATH") ?? ""),
            ("OUT_DIR", root.join("out").toString()),
            ("CJPM_MANIFEST_DIR", root.toString()),
            ("TARGET", LINUX),
            ("HOST", LINUX),
            ("NUM_JOBS", "3"),
            ("OPT_LEVEL", "2"),
            ("DEBUG", "false")
        ])
        write("lib/CMakeLists.txt", "cmake_minimum_required(VERSION 3.13)\nproject(greet C)\n" +
            "option(GREET_LOUD \"\" OFF)\nadd_library(greet STATIC greet.c)\n" +
            "if(GREET_LOUD)\n  target_compile_definitions(greet PRIVATE LOUD)\nendif()\n" +
            "install(TARGETS greet ARCHIVE DESTINATION \${CMAKE_INSTALL_LIBDIR})\n" +
            "install(FILES greet.h DESTINATION include)\n")
        write("lib/greet.h", "int greet(void);\n")
        write("lib/greet.c", "int greet(void) { return 7; }\n#ifdef LOUD\nint greet_loud(void) { return 8; }\n" +
            "#endif\n" +
            "#ifdef EXTRA\nint greet_extra(void) { return 9; }\n#endif\n")
    }

    @AfterEach
    func tearDown(): Unit {
        remove(root, recursive: true)
    }

    private func write(name: String, text: String): Unit {
        let path = root.join(name)
        ensureDir(path.parent)
        File.writeTo(path, text.toArray())
    }

    private func config(): Config {
        let sink = lines
        Config(Path("lib"), BuildEnv(variables), directives: Directives({line: String => sink.add(line)}))
    }

    /** Arguments of the configure step for `target`, without running CMake. */
    private func configure(config: Config, target: String, host!: String = LINUX): Array<String> {
        let out = root.join("out")
        ensureDir(out.join("build"))
        config.configureCommand(Toolchain(BuildEnv(variables), target, host), root.join("lib"), out, out.join("build"),
            None)
    }

    private func symbols(library: Path): String {
        runCommand("nm", ["-g", "--defined-only", library.toString()]).stdout
    }

    @TestCase
    func buildsAndInstallsAProject(): Unit {
        variables["CJPM_MANIFEST_LINKS"] = "greet"
        let prefix = config().define("GREET_LOUD", true).cflag("-DEXTRA").build()
        @Expect(prefix, root.join("out"))
        @Expect(exists(prefix.join("include/greet.h")), true)
        let text = symbols(prefix.join("lib/libgreet.a"))
        @Expect(text.contains("T greet\n"), true)
        @Expect(text.contains("T greet_loud"), true)
        @Expect(text.contains("T greet_extra"), true)
        @Expect(lines.toArray(), ["cjpm::metadata=root=${prefix}"])
    }

    @TestCase
    func rebuildsAfterTheGeneratorChanged(): Unit {
        config().generator("Unix Makefiles").build()
        let cache = root.join("out/build/CMakeCache.txt")
        @Expect(String.fromUtf8(File.readFrom(cache)).contains("CMAKE_GENERATOR:INTERNAL=Unix Makefiles"), true)
        if (findExecutable("ninja").isSome()) {
            config().build()
            @Expect(String.fromUtf8(File.readFrom(cache)).contains("CMAKE_GENERATOR:INTERNAL=Ninja"), true)
        }
    }

    @TestCase
    func buildsWithoutInstalling(): Unit {
        let prefix = config().noBuildTarget(true).build()
        @Expect(exists(prefix.join("build/libgreet.a")), true)
        @Expect(exists(prefix.join("lib")), false)
        config().buildTarget("greet").outDir("second").build()
        @Expect(exists(root.join("second/build/libgreet.a")), true)
        @Expect(lines.size, 0)
    }

    @TestCase
    func reportsFailures(): Unit {
        write("lib/greet.c", "int greet( {\n")
        let message = try {
            config().build()
            ""
        } catch (e: CMakeException) {
            e.message
        }
        @Expect(message.contains("greet.c"), true)
        let missingDir = @AssertThrows(Config(Path("absent"), BuildEnv(variables)).build())
        @Expect(missingDir is CMakeException)
        variables["CMAKE"] = "no-such-cmake"
        let missingTool = @AssertThrows(config().build())
        @Expect(missingTool is CMakeException)
    }

    @TestCase
    func derivesTheBuildType(): Unit {
        func profile(level: String, debug: String): String {
            variables["OPT_LEVEL"] = level
            variables["DEBUG"] = debug
            config().effectiveProfile()
        }
        @Expect(profile("0", "true"), "Debug")
        @Expect(profile("0", "false"), "Debug")
        @Expect(profile("2", "true"), "RelWithDebInfo")
        @Expect(profile("3", "false"), "Release")
        @Expect(profile("s", "false"), "MinSizeRel")
        @Expect(config().profile("Custom").effectiveProfile(), "Custom")
    }

    @TestCase
    func assemblesCommands(): Unit {
        @Expect(config().buildArg("-k").buildCommand(Path("/b")),
            ["--build", "/b", "--config", "Release", "--parallel", "3", "--target", "install", "--", "-k"])
        let args = configure(config().define("CMAKE_BUILD_TYPE", "Debug").configureArg("--fresh")
            .staticCrt(true).veryVerbose(true), LINUX)
        @Expect(args.contains("-DCMAKE_BUILD_TYPE=Debug"), true)
        @Expect(args.contains("-DCMAKE_BUILD_TYPE=Release"), false)
        @Expect(args.contains("-DCMAKE_EXE_LINKER_FLAGS=-static"), true)
        @Expect(args.contains("-DCMAKE_VERBOSE_MAKEFILE=ON"), true)
        @Expect(args.contains("-DCMAKE_POSITION_INDEPENDENT_CODE=ON"), true)
        @Expect(args[args.size - 1], "--fresh")
    }

    @TestCase
    func rejectsMissingTargetCxx(): Unit {
        variables["TARGET_CC"] = findExecutable("cc").getOrThrow().toString()
        variables["CXX"] = "c++"
        variables["CXX_aarch64_linux_gnu"] = root.join("missing-cxx").toString()
        let error = @AssertThrows(configure(config(), "aarch64-linux-gnu"))
        @Expect(error is CMakeException)
        @Expect(error.message.contains("missing-cxx"))
    }

    @TestCase
    func permitsCOnlyWithoutCxx(): Unit {
        variables["CC"] = findExecutable("cc").getOrThrow().toString()
        variables["PATH"] = root.toString()
        let args = configure(config(), LINUX)
        @Expect(args.contains("-DCMAKE_C_COMPILER=${variables["CC"]}"))
        @Expect(!(args |> any {arg: String => arg.startsWith("-DCMAKE_CXX_COMPILER=")}))
    }

    @TestCase
    func configuresMinGW(): Unit {
        if (findExecutable("x86_64-w64-mingw32-gcc").isNone()) {
            return
        }
        let args = configure(config(), "x86_64-w64-mingw32")
        @Expect(args.contains("-DCMAKE_SYSTEM_NAME=Windows"), true)
        @Expect(args.contains("-DCMAKE_SYSTEM_PROCESSOR=AMD64"), true)
        @Expect(args |> any {a: String => a.startsWith("-DCMAKE_C_COMPILER=") && a.endsWith("mingw32-gcc")}, true)
        @Expect(args.contains("-DCMAKE_POSITION_INDEPENDENT_CODE=ON"), false)
        let prefix = config().target("x86_64-w64-mingw32").build()
        @Expect(symbols(prefix.join("lib/libgreet.a")).contains("T greet"), true)
    }

    @TestCase
    func configuresPlatformToolchainFiles(): Unit {
        ensureDir(root.join("ndk/toolchains/llvm/prebuilt"))
        variables["ANDROID_NDK_HOME"] = root.join("ndk").toString()
        let android = configure(config(), "aarch64-linux-android31")
        @Expect(android.contains("-DCMAKE_TOOLCHAIN_FILE=${root}/ndk/build/cmake/android.toolchain.cmake"), true)
        @Expect(android.contains("-DANDROID_ABI=arm64-v8a"), true)
        @Expect(android.contains("-DANDROID_PLATFORM=android-31"), true)
        @Expect(android |> any {a: String => a.startsWith("-DCMAKE_C_COMPILER=")}, false)

        ensureDir(root.join("native/sysroot"))
        variables["OHOS_SDK_NATIVE"] = root.join("native").toString()
        let ohos = configure(config(), "aarch64-linux-ohos")
        @Expect(ohos.contains("-DCMAKE_TOOLCHAIN_FILE=${root}/native/build/cmake/ohos.toolchain.cmake"), true)
        @Expect(ohos.contains("-DOHOS_ARCH=arm64-v8a"), true)

        variables.remove("ANDROID_NDK_HOME")
        let missingSdk = @AssertThrows(configure(config(), "aarch64-linux-android31"))
        @Expect(missingSdk is CMakeException)
    }

    @TestCase
    func configuresAppleAndWasi(): Unit {
        if (findExecutable("clang").isNone()) {
            return
        }
        variables["MACOSX_DEPLOYMENT_TARGET"] = "13.0"
        variables["SDKROOT"] = "/sdk"
        let apple = configure(config(), "aarch64-apple-darwin")
        for (expected in ["-DCMAKE_SYSTEM_NAME=Darwin", "-DCMAKE_OSX_ARCHITECTURES=arm64",
            "-DCMAKE_OSX_DEPLOYMENT_TARGET=13.0", "-DCMAKE_OSX_SYSROOT=/sdk"]) {
            @Expect(apple.contains(expected), true)
        }
        let wasi = configure(config(), "wasm32-unknown-wasi")
        @Expect(wasi.contains("-DCMAKE_SYSTEM_NAME=WASI"), true)
        @Expect(wasi.contains("-DCMAKE_C_FLAGS=--target=wasm32-unknown-wasi"), true)
    }

    @TestCase
    func undefineRemovesEarlierAndDefaultValues(): Unit {
        let arguments = configure(config().define("A", "1").undefine("A").undefine("CMAKE_BUILD_TYPE").undefine("B")
            .define("B", "2"), LINUX)
        @Expect(arguments.contains("-UA"))
        @Expect(!arguments.contains("-DA=1"))
        @Expect(!(arguments |> any {text: String => text.startsWith("-DCMAKE_BUILD_TYPE=")}))
        @Expect(arguments.contains("-DB=2"))
        @Expect(!arguments.contains("-UB"))
    }

    @TestCase
    func assemblerFlagsAndSysroot(): Unit {
        variables["CMAKE_SYSROOT_x86_64_unknown_linux_gnu"] = "/sysroot"
        let arguments = configure(config().asmflag("-DFAST=1"), LINUX)
        @Expect(arguments |> any {text: String => text.startsWith("-DCMAKE_ASM_FLAGS=") && text.endsWith("-DFAST=1")})
        @Expect(!(arguments |> any {text: String => text.startsWith("-DCMAKE_ASM_COMPILER")}))
        @Expect(arguments.contains("-DCMAKE_SYSROOT=/sysroot"))
        variables["CMAKE_SYSROOT"] = "/ignored"
        let chosen = configure(config().define("CMAKE_SYSROOT", "/chosen"), LINUX)
        @Expect(chosen.contains("-DCMAKE_SYSROOT=/chosen"))
        @Expect(!chosen.contains("-DCMAKE_SYSROOT=/sysroot"))
    }

    @TestCase
    func configuresOnceWhenAsked(): Unit {
        let library = config().alwaysConfigure(false).build().join("lib/libgreet.a")
        @Expect(symbols(library).contains("greet"))
        config().alwaysConfigure(false).define("GREET_LOUD", "ON").build()
        @Expect(!symbols(library).contains("greet_loud"))
        // CMake can skip the install when both archives have the same whole-second timestamp.
        config().env("CMAKE_INSTALL_ALWAYS", "1").define("GREET_LOUD", "ON").build()
        @Expect(symbols(library).contains("greet_loud"))
    }
}
