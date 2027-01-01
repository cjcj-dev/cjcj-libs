package pkg_config

import build_env.*
import std.collection.*
import std.env.{getTempDirectory, getVariable}
import std.fs.*
import std.unittest.*
import std.unittest.testmacro.*

private const LINUX: String = "x86_64-unknown-linux-gnu"

@Test
class ParseTest {
    @TestCase
    func splitsEscapesAndQuotes(): Unit {
        @Expect(splitFlags(" -I/a\\ b  -DX=\\\"v\\\" \"-L/c d\" '-l e'\n"), ["-I/a b", "-DX=\"v\"", "-L/c d", "-l e"])
        @Expect(splitFlags("  \n").size, 0)
    }

    @TestCase
    func sortsFlagsIntoFields(): Unit {
        let flags = ParsedFlags("-I/inc -isystem /sys/inc -I/inc -DA -DB=1=2 -L/lib -lfoo -lfoo -lbar " +
            "-F/fw -framework Cocoa -Wl,-framework,Metal -Wl,-rpath,/lib -pthread /opt/libz.a")
        @Expect(flags.includePaths.toArray(), [Path("/inc"), Path("/sys/inc")])
        @Expect(flags.defines.get("A") == Some(None<String>), true)
        @Expect(flags.defines.get("B") == Some(Some("1=2")), true)
        @Expect(flags.linkPaths.toArray(), [Path("/lib")])
        @Expect(flags.libs.toArray(), ["foo", "foo", "bar"])
        @Expect(flags.frameworkPaths.toArray(), [Path("/fw")])
        @Expect(flags.frameworks.toArray(), ["Cocoa", "Metal"])
        @Expect(flags.linkArgs.toArray(), ["-Wl,-rpath,/lib"])
        @Expect(flags.linkFiles.toArray(), [Path("/opt/libz.a")])
    }
}

@Test
class ConfigTest {
    private var root = Path(".")
    private var variables = HashMap<String, String>()
    private let lines = ArrayList<String>()

    @BeforeEach
    func setUp(): Unit {
        root = canonicalize(Directory.createTemp(getTempDirectory()))
        lines.clear()
        Directory.create(root.join("lib/pkgconfig"), recursive: true)
        File.writeTo(root.join("lib/libdemo.a"), Array<Byte>())
        File.writeTo(root.join("lib/pkgconfig/demo.pc"), ("prefix=${root}\nName: demo\nDescription: demo\n" +
            "Version: 1.4.2\nLibs: -L\${prefix}/lib -ldemo\nLibs.private: -lm\n" +
            "Cflags: -I\${prefix}/include -DDEMO=1\n").toArray())
        variables = HashMap<String, String>([
            ("PATH", getVariable("PATH") ?? ""),
            ("TARGET", LINUX),
            ("HOST", LINUX),
            ("PKG_CONFIG_PATH", root.join("lib/pkgconfig").toString())
        ])
    }

    @AfterEach
    func tearDown(): Unit {
        remove(root, recursive: true)
    }

    private func config(): Config {
        let sink = lines
        Config(BuildEnv(variables), directives: Directives({line: String => sink.add(line)})).envMetadata(false)
    }

    private func reason(config: Config, name: String): String {
        try {
            config.probe(name)
            "found"
        } catch (e: PkgConfigException) {
            match (e.reason) {
                case Disabled(variable) => "disabled by ${variable}"
                case CrossCompilation => "cross"
                case NotInstalled => "not installed"
                case NotFound => "not found"
            }
        }
    }

    @TestCase
    func preservesOrderedLinkInputs(): Unit {
        // Echo a fixed token stream without relying on a particular pkg-config's deduplication.
        variables["PKG_CONFIG"] = "/bin/echo"
        let library = config().arg("-Wl,--start-group -la -lb -la -Wl,--end-group /lib/a.a /lib/a.a")
            .arg("-framework Cocoa -Wl,-framework,Cocoa -Xlinker -z -Xlinker now -Wl,-s -Wl,-s").probe("demo")
        @Expect(library.libs, ["a", "b", "a"])
        @Expect(library.frameworks, ["Cocoa", "Cocoa"])
        @Expect(library.linkArgs, ["-Wl,--start-group", "-Wl,--end-group", "-Xlinker", "-z", "-Xlinker", "now",
            "-Wl,-s", "-Wl,-s"])
        @Expect(!library.cflags.contains("-Xlinker"))
        @Expect(lines.toArray(), ["cjpm::link-arg=-Wl,--start-group", "cjpm::link-lib=a", "cjpm::link-lib=b",
            "cjpm::link-lib=a", "cjpm::link-arg=-Wl,--end-group", "cjpm::link-arg=/lib/a.a", "cjpm::link-arg=/lib/a.a",
            "cjpm::link-lib=framework=Cocoa", "cjpm::link-lib=framework=Cocoa", "cjpm::link-arg=-Xlinker",
            "cjpm::link-arg=-z", "cjpm::link-arg=-Xlinker", "cjpm::link-arg=now", "cjpm::link-arg=-Wl,-s",
            "cjpm::link-arg=-Wl,-s"])
    }

    @TestCase
    func probesAPackage(): Unit {
        let library = config().probe("demo")
        @Expect(library.version, "1.4.2")
        @Expect(library.libs, ["demo"])
        @Expect(library.linkPaths, [root.join("lib")])
        @Expect(library.includePaths, [root.join("include")])
        @Expect(library.defines.get("DEMO") == Some(Some("1")), true)
        @Expect(lines.toArray(), ["cjpm::link-search=native=${root}/lib", "cjpm::link-lib=demo"])
    }

    @TestCase
    func linksStaticallyOnRequest(): Unit {
        let expected = ["cjpm::link-search=native=${root}/lib", "cjpm::link-lib=static=demo", "cjpm::link-lib=m"]
        @Expect(config().statik(true).probe("demo").libs, ["demo", "m"])
        @Expect(lines.toArray(), expected)
        lines.clear()
        variables["DEMO_STATIC"] = "1"
        config().probe("demo")
        @Expect(lines.toArray(), expected)
        lines.clear()
        config().statik(false).probe("demo")
        @Expect(lines.contains("cjpm::link-lib=demo"), true)
        @Expect(hasStaticArchive("demo", [root.join("lib")], root), false)
    }

    @TestCase
    func checksVersions(): Unit {
        @Expect(config().atleastVersion("1.4").probe("demo").version, "1.4.2")
        @Expect(config().exactVersion("1.4.2").probe("demo").version, "1.4.2")
        @Expect(config().rangeVersion("1.0", "2.0").probe("demo").version, "1.4.2")
        @Expect(reason(config().atleastVersion("1.5"), "demo"), "not found")
        @Expect(reason(config().exactVersion("1.4"), "demo"), "not found")
        @Expect(reason(config().rangeVersion("1.0", "1.4.2"), "demo"), "not found")
        @Expect(reason(config(), "no-such-package"), "not found")
    }

    @TestCase
    func controlsMetadata(): Unit {
        config().cjpmMetadata(false).probe("demo")
        @Expect(lines.size, 0)
        config().cjpmMetadata(false).envMetadata(true).probe("demo")
        @Expect(lines.contains("cjpm::rerun-if-env-changed=PKG_CONFIG_PATH"), true)
        @Expect(lines.contains("cjpm::rerun-if-env-changed=DEMO_NO_PKG_CONFIG"), true)
        lines.clear()
        // A failed probe still depends on the variables that made it fail.
        reason(config().envMetadata(true), "no-such-package")
        @Expect(lines.contains("cjpm::rerun-if-env-changed=PKG_CONFIG_PATH"), true)
    }

    @TestCase
    func guardsX32FromHostPackages(): Unit {
        let x32 = "x86_64-unknown-linux-gnux32"
        variables["HOST_PKG_CONFIG_ALLOW_CROSS"] = "1"
        @Expect(reason(config().target(x32), "demo"), "cross")
        variables["CJPM_TARGET"] = x32
        @Expect(reason(config(), "demo"), "cross")
        variables["TARGET_PKG_CONFIG_ALLOW_CROSS"] = "1"
        @Expect(reason(config(), "demo"), "found")
    }

    @TestCase
    func explainsWhyAProbeIsNotPossible(): Unit {
        variables["DEMO_NO_PKG_CONFIG"] = "1"
        @Expect(reason(config(), "demo"), "disabled by DEMO_NO_PKG_CONFIG")
        variables.remove("DEMO_NO_PKG_CONFIG")

        @Expect(reason(config().target("aarch64-linux-gnu"), "demo"), "cross")
        variables["PKG_CONFIG_ALLOW_CROSS"] = "1"
        @Expect(reason(config().target("aarch64-linux-gnu"), "demo"), "found")
        variables["PKG_CONFIG_ALLOW_CROSS"] = "0"
        @Expect(reason(config().target("aarch64-linux-gnu"), "demo"), "cross")

        variables["PKG_CONFIG"] = "no-such-pkg-config"
        @Expect(reason(config(), "demo"), "not installed")
    }

    @TestCase
    func metadataAliasesAndCompilerFlags(): Unit {
        let library = config().emitMetadata(false).probe("demo")
        @Expect(library.cflags, ["-I${root}/include", "-DDEMO=1"])
        @Expect(lines.isEmpty())
        config().cargoMetadata(false).probe("demo")
        @Expect(lines.isEmpty())
        config().cargoMetadata(true).probe("demo")
        @Expect(!lines.isEmpty())
    }

    @TestCase
    func parsesSeparatedOptionsAndVersionedLibraries(): Unit {
        let flags = ParsedFlags("-pthread -I /inc -isystem /sys -D A=1 -L /lib -l foo /lib/libz.so.1 /lib/notes.txt -L")
        @Expect(flags.cflags.toArray(), ["-pthread", "-I/inc", "-isystem", "/sys", "-DA=1"])
        @Expect(flags.includePaths.toArray(), [Path("/inc"), Path("/sys")])
        @Expect(flags.linkPaths.toArray(), [Path("/lib")])
        @Expect(flags.libs.toArray(), ["foo"])
        @Expect(flags.linkFiles.toArray(), [Path("/lib/libz.so.1")])
    }
}
