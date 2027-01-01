package vcpkg

import build_env.*
import std.collection.*
import std.env.getTempDirectory
import std.fs.*
import std.unittest.*
import std.unittest.testmacro.*

@Test
class ConfigTest {
    private var root = Path(".")
    private let variables = HashMap<String, String>()
    private let lines = ArrayList<String>()

    @BeforeEach
    func setUp(): Unit {
        root = canonicalize(Directory.createTemp(getTempDirectory()))
        variables.clear()
        variables["VCPKG_ROOT"] = root.toString()
        variables["TARGET"] = "x86_64-unknown-linux-gnu"
        lines.clear()
    }

    @AfterEach
    func tearDown(): Unit {
        remove(root, recursive: true)
    }

    private func config(): Config {
        let sink = lines
        Config(BuildEnv(variables), directives: Directives({line: String => sink.add(line)}))
    }

    private func install(path: String): Path {
        let file = root.join("installed").join(path)
        Directory.create(file.parent, recursive: true)
        File.writeTo(file, [])
        file
    }

    @TestCase
    func targetOverridesHostLibrary(): Unit {
        install("x64-linux/lib/libz.so")
        variables["CJPM_TARGET"] = "aarch64-unknown-linux-gnu"
        let missing = @AssertThrows(config().findLibrary("z"))
        @Expect(missing is VcpkgException)
        @Expect(lines.isEmpty())
        let path = install("arm64-linux/lib/libz.a")
        let lib = config().findLibrary("z")
        @Expect(lib.linkFile, path)
        @Expect(lib.includeDir, root.join("installed/arm64-linux/include"))
        @Expect(lines.toArray(), ["cjpm::link-search=native=${path.parent}", "cjpm::link-lib=static=z"])
    }

    @TestCase
    func targetFallbackAndSharedLibrary(): Unit {
        let file = install("x64-linux/lib/libdemo.so")
        @Expect(config().findLibrary("demo").linkFile, file)
        @Expect(lines[1], "cjpm::link-lib=dylib=demo")
    }

    @TestCase
    func windowsAndAppleTargets(): Unit {
        for ((target, triplet, name) in [("x86_64-pc-windows-msvc", "x64-windows", "demo.lib"),
            ("x86_64-w64-mingw32", "x64-mingw-dynamic", "libdemo.dll.a"),
            ("aarch64-apple-darwin", "arm64-osx", "libdemo.dylib"),
            ("aarch64-linux-android31", "arm64-android", "libdemo.a")]) {
            variables["CJPM_TARGET"] = target
            let path = install("${triplet}/lib/${name}")
            @Expect(config().findLibrary("demo").linkFile, path)
        }
        @Expect(lines[1], "cjpm::link-lib=demo")
    }

    @TestCase
    func customTripletAndDebugLayout(): Unit {
        variables["VCPKG_TARGET_TRIPLET"] = "arm64-linux"
        let path = install("x64-windows-static/debug/lib/zd.lib")
        @Expect(config().triplet("x64-windows-static").debug(true).findLibrary("zd").linkFile, path)
        install("arm64-linux/lib/libz.a")
        @Expect(config().findLibrary("z").triplet, "arm64-linux")
    }

    @TestCase
    func rejectsInvalidInputsBeforeEmitting(): Unit {
        Directory.create(root.join("installed/x64-linux/lib/libz.a"), recursive: true)
        let directory = @AssertThrows(config().findLibrary("z"))
        @Expect(directory is VcpkgException)
        let traversal = @AssertThrows(config().triplet("..").findLibrary("z"))
        @Expect(traversal is VcpkgException)
        let multiline = @AssertThrows(config().findLibrary("z\ncjpm::error=bad"))
        @Expect(multiline is VcpkgException)
        variables["CJPM_TARGET"] = "not-a-triple"
        let invalid = @AssertThrows(config().findLibrary("z"))
        @Expect(invalid is VcpkgException)
        variables.remove("VCPKG_ROOT")
        let unset = @AssertThrows(config().findLibrary("z"))
        @Expect(unset is BuildEnvException)
        @Expect(lines.isEmpty())
    }
}
