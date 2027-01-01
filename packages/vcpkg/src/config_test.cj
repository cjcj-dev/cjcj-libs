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
        if (!exists(file.parent)) {
            Directory.create(file.parent, recursive: true)
        }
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

    @TestCase
    func defaultTripletAppliesToMatchingTargetsOnly(): Unit {
        variables["HOST"] = "x86_64-unknown-linux-gnu"
        variables["VCPKG_DEFAULT_TRIPLET"] = "x64-linux-release"
        let native = install("x64-linux-release/lib/libz.a")
        let cross = install("arm64-linux/lib/libz.a")
        @Expect(config().findLibrary("z").linkFile, native)
        variables["CJPM_TARGET"] = "aarch64-unknown-linux-gnu"
        @Expect(config().findLibrary("z").linkFile, cross)
        variables["VCPKG_DEFAULT_TRIPLET"] = "arm64-linux-release"
        let release = install("arm64-linux-release/lib/libz.a")
        @Expect(config().findLibrary("z").linkFile, release)
        variables["VCPKG_TARGET_TRIPLET"] = "arm64-linux"
        @Expect(config().findLibrary("z").linkFile, cross)
    }

    @TestCase
    func requiresExplicitTripletForX32(): Unit {
        variables["HOST"] = "x86_64-unknown-linux-gnu"
        variables["CJPM_TARGET"] = "x86_64-unknown-linux-gnux32"
        variables["VCPKG_DEFAULT_TRIPLET"] = "x64-linux-release"
        install("x64-linux-release/lib/libz.a")
        install("x64-linux/lib/libz.a")
        let invalid = @AssertThrows(config().findLibrary("z"))
        @Expect(invalid is VcpkgException)
        @Expect(lines.isEmpty())
        let custom = install("x32-linux/lib/libz.a")
        variables["VCPKG_TARGET_TRIPLET"] = "x32-linux"
        @Expect(config().findLibrary("z").linkFile, custom)

        variables.remove("VCPKG_TARGET_TRIPLET")
        variables["HOST"] = "x86_64-unknown-linux-gnux32"
        variables["CJPM_TARGET"] = "x86_64-unknown-linux-gnu"
        @Expect(config().findLibrary("z").triplet, "x64-linux")
    }

    @TestCase
    func linkagePreference(): Unit {
        let shared = install("x64-linux/lib/libz.so")
        let archive = install("x64-linux/lib/libz.a")
        @Expect(config().findLibrary("z").linkFile, shared)
        @Expect(config().dynamic(false).findLibrary("z").linkFile, archive)
        variables["VCPKG_DYNAMIC"] = "0"
        @Expect(config().findLibrary("z").linkFile, archive)
        @Expect(config().dynamic(true).findLibrary("z").linkFile, shared)
        variables["VCPKG_DYNAMIC"] = "maybe"
        let invalid = @AssertThrows(config().findLibrary("z"))
        @Expect(invalid is VcpkgException)
    }

    @TestCase
    func triesTheLinkageVariantsOfAPlatform(): Unit {
        variables["TARGET"] = "x86_64-w64-mingw32"
        install("x64-mingw-static/lib/libz.a")
        let mingw = config().findLibrary("z")
        @Expect(mingw.triplet, "x64-mingw-static")
        @Expect(mingw.binDir, root.join("installed/x64-mingw-static/bin"))
        let missing = @AssertThrows(config().dynamic(true).findLibrary("z"))
        @Expect(missing.message.contains("x64-mingw-dynamic"))
        variables["TARGET"] = "x86_64-pc-windows-msvc"
        install("x64-windows/lib/z.lib")
        install("x64-windows-static/lib/z.lib")
        lines.clear()
        @Expect(config().findLibrary("z").kind.isNone())
        @Expect(lines[1], "cjpm::link-lib=z")
        config().dynamic(false).findLibrary("z")
        @Expect(lines[3], "cjpm::link-lib=static=z")
        variables["TARGET"] = "aarch64-apple-darwin"
        install("arm64-osx-dynamic/lib/libz.dylib")
        @Expect(config().findLibrary("z").triplet, "arm64-osx-dynamic")
    }

    @TestCase
    func metadataSwitchesAndInstalledDirectory(): Unit {
        let file = root.join("vcpkg_installed/x64-linux/debug/lib/libz.a")
        Directory.create(file.parent, recursive: true)
        File.writeTo(file, [])
        variables.remove("VCPKG_ROOT")
        variables["CJPM_MANIFEST_DIR"] = root.toString()
        let found = config().installedDir("vcpkg_installed").debug(true).emitMetadata(false).findLibrary("z")
        @Expect(found.linkFile, file)
        @Expect(found.binDir, root.join("vcpkg_installed/x64-linux/debug/bin"))
        @Expect(lines.isEmpty())
        config().installedDir(root.join("vcpkg_installed")).debug(true).cjpmMetadata(false).envMetadata(true)
            .findLibrary("z")
        @Expect(lines.toArray(), ["cjpm::rerun-if-env-changed=VCPKG_ROOT",
            "cjpm::rerun-if-env-changed=VCPKG_TARGET_TRIPLET", "cjpm::rerun-if-env-changed=VCPKG_DEFAULT_TRIPLET",
            "cjpm::rerun-if-env-changed=VCPKG_DYNAMIC"])
    }
}
