package cc

import build_env.*
import fs_glob.*
import std.collection.*
import std.env.{getTempDirectory}
import std.fs.*
import std.unittest.*
import std.unittest.testmacro.*

private const LINUX: String = "x86_64-unknown-linux-gnu"

@Test
class ToolchainTest {
    private var root = Path(".")

    @BeforeEach
    func setUp(): Unit {
        root = canonicalize(Directory.createTemp(getTempDirectory()))
    }

    @AfterEach
    func tearDown(): Unit {
        remove(root, recursive: true)
    }

    private func tool(name: String): Path {
        let path = root.join(name)
        ensureDir(path.parent)
        File.writeTo(path, "#!/bin/sh\n".toArray())
        FileInfo(path).setExecutable(true)
        path
    }

    private func chain(target: String, pairs: Array<(String, String)>, host!: String = LINUX): Toolchain {
        let variables = HashMap<String, String>(pairs)
        if (!variables.contains("PATH")) {
            variables["PATH"] = root.join("bin").toString()
        }
        Toolchain(BuildEnv(variables), target, host)
    }

    @TestCase
    func findsNativeTools(): Unit {
        let gcc = tool("bin/gcc")
        @Expect(chain(LINUX, []).findCompiler(false, None).path, gcc)
        let clang = tool("bin/clang")
        @Expect(chain(LINUX, []).findCompiler(false, None).path, clang)
        let cc = tool("bin/cc")
        @Expect(chain(LINUX, []).findCompiler(false, None).path, cc)
        let noCpp = @AssertThrows(chain(LINUX, []).findCompiler(true, None))
        @Expect(noCpp is CcException)
        let ar = tool("bin/ar")
        @Expect(chain(LINUX, []).findArchiver(None, cc), ar)
    }

    @TestCase
    func findsCrossTools(): Unit {
        tool("bin/cc")
        tool("bin/ar")
        let gcc = tool("bin/aarch64-linux-gnu-gcc")
        let ar = tool("bin/aarch64-linux-gnu-ar")
        let cross = chain("aarch64-unknown-linux-gnu", [])
        @Expect(cross.findCompiler(false, None).path, gcc)
        @Expect(cross.findArchiver(None, gcc), ar)
        let hf = tool("bin/arm-linux-gnueabihf-g++")
        @Expect(chain("armv7-unknown-linux-gnueabihf", []).findCompiler(true, None).path, hf)
        let custom = tool("bin/my-gcc")
        @Expect(chain("riscv64-unknown-linux-gnu", [("CROSS_COMPILE", "my-")]).findCompiler(false, None).path, custom)
        // A host compiler must not be used silently for another target.
        let noCross = @AssertThrows(chain("x86_64-w64-mingw32", []).findCompiler(false, None))
        @Expect(noCross is CcException)
    }

    @TestCase
    func honoursVariablesAndLaunchers(): Unit {
        let ccache = tool("bin/ccache")
        let clang = tool("bin/clang")
        let wrapped = chain(LINUX, [("CC", "ccache clang -m32")]).findCompiler(false, None)
        @Expect(wrapped.path, clang)
        @Expect(wrapped.wrapper, Some(ccache))
        @Expect(wrapped.extraArgs, ["-m32"])
        let spaced = tool("bin/my tools/cc")
        @Expect(chain(LINUX, [("HOST_CC", spaced.toString())]).findCompiler(false, None).path, spaced)
        @Expect(chain(LINUX, [("CC", "clang")]).findCompiler(false, Some("ccache")).path, ccache)
        let missing = @AssertThrows(chain(LINUX, [("CC", "missing-cc")]).findCompiler(false, None))
        @Expect(missing is CcException)
        let ar = tool("sdk/llvm-ar")
        @Expect(chain(LINUX, [("CJPM_AR", ar.toString())]).findArchiver(None, clang), ar)
    }

    @TestCase
    func preservesQuotedCompilerArguments(): Unit {
        let launcher = tool("bin/ccache")
        let compiler = tool("bin/my tools/cc")
        let command = "ccache\t'${compiler}' -DNAME=\"two words\" '' #literal"
        let candidate = chain(LINUX, [("CC", command)]).findCompiler(false, None)
        @Expect(candidate.wrapper, Some(launcher))
        @Expect(candidate.path, compiler)
        @Expect(candidate.extraArgs, ["-DNAME=two words", "", "#literal"])
        let malformed = @AssertThrows(chain(LINUX, [("CXX", "ccache cc 'open")]).findCompiler(true, None))
        @Expect(malformed is CcException)
        @Expect(malformed.message.contains("quot"))
    }

    @TestCase
    func selectsTheX32AbiForGnu(): Unit {
        let cross = chain("x86_64-unknown-linux-gnux32", [])
        let gcc = CompilerCandidate(tool("bin/gcc"))
        @Expect(targetFlags(cross, gcc, ToolFamily.Gnu), ["-mx32"])
    }

    @TestCase
    func findsAndroidNdkTools(): Unit {
        let bin = "ndk/toolchains/llvm/prebuilt/linux-x86_64/bin"
        let clang = tool("${bin}/aarch64-linux-android31-clang")
        let ar = tool("${bin}/llvm-ar")
        let ndk = ("ANDROID_NDK_HOME", root.join("ndk").toString())
        let android = chain("aarch64-linux-android31", [ndk])
        @Expect(android.findCompiler(false, None).path, clang)
        @Expect(android.findArchiver(None, clang), ar)
        @Expect(targetFlags(android, CompilerCandidate(clang), ToolFamily.Clang), Array<String>())
        let plain = tool("${bin}/clang")
        let other = chain("armv7a-linux-androideabi", [ndk, ("ANDROID_PLATFORM", "android-24")])
        @Expect(other.findCompiler(false, None).path, plain)
        @Expect(targetFlags(other, CompilerCandidate(plain), ToolFamily.Clang),
            ["--target=armv7a-linux-androideabi24"])
    }

    @TestCase
    func findsOhosAndWasiSdks(): Unit {
        let ohosClang = tool("ohos/native/llvm/bin/clang")
        ensureDir(root.join("ohos/native/sysroot"))
        let ohos = chain("aarch64-linux-ohos", [("OHOS_SDK_HOME", root.join("ohos").toString())])
        @Expect(ohos.findCompiler(false, None).path, ohosClang)
        @Expect(targetFlags(ohos, CompilerCandidate(ohosClang), ToolFamily.Clang),
            ["--target=aarch64-linux-ohos", "--sysroot=${root}/ohos/native/sysroot", "-D__MUSL__"])

        let wasiClang = tool("wasi/bin/clang++")
        let wasi = chain("wasm32-unknown-wasi", [("WASI_SDK_PATH", root.join("wasi").toString())])
        @Expect(wasi.findCompiler(true, None).path, wasiClang)
        @Expect(targetFlags(wasi, CompilerCandidate(wasiClang), ToolFamily.Clang),
            ["--target=wasm32-unknown-wasi", "--sysroot=${root}/wasi/share/wasi-sysroot"])
    }

    @TestCase
    func selectsAppleTargets(): Unit {
        let sdk = [("SDKROOT", "/sdk")]
        let candidate = CompilerCandidate(Path("/usr/bin/clang"))
        @Expect(targetFlags(chain("aarch64-apple-darwin", sdk), candidate, ToolFamily.Clang),
            ["--target=arm64-apple-macosx11.0", "-isysroot", "/sdk"])
        @Expect(chain("aarch64-apple-darwin22", []).clangTriple(), "arm64-apple-macosx11.0")
        @Expect(chain("x86_64-apple-darwin", [("MACOSX_DEPLOYMENT_TARGET", "12.3")]).clangTriple(),
            "x86_64-apple-macosx12.3")
        @Expect(chain("arm64-apple-ios13-simulator", []).clangTriple(), "arm64-apple-ios13-simulator")
        @Expect(targetFlags(chain("x86_64-apple-darwin", []), candidate, ToolFamily.Gnu),
            ["-arch", "x86_64", "-mmacosx-version-min=10.12"])
    }

    @TestCase
    func parsesDepfiles(): Unit {
        @Expect(parseDepfile("out/a.o: src/a.c \\\n  my\\ dir/a.h /usr/x$$y.h \\\r\n C:/inc/b.h\n\nsrc/a.h:\n"),
            ["src/a.c", "my dir/a.h", "/usr/x$y.h", "C:/inc/b.h"])
        @Expect(parseDepfile("C:/out/a.o: a.c"), ["a.c"])
        @Expect(parseDepfile("").size, 0)
    }

    @TestCase
    func hashesLikeFnv1a(): Unit {
        @Expect(Fnv.hex(Fnv.update(Fnv.SEED, "a".toArray())), "af63dc4c8601ec8c")
        @Expect(Fnv.hex(Fnv.update(Fnv.SEED, "foobar".toArray())), "85944171f73967e8")
        @Expect(Fnv.update(Fnv.update(Fnv.SEED, "ab"), "c") == Fnv.update(Fnv.update(Fnv.SEED, "a"), "bc"), false)
    }
}
