package autocfg

import build_env.*
import cc.CcException
import std.collection.*
import std.env.getTempDirectory
import std.fs.*
import std.unittest.*
import std.unittest.testmacro.*

@Test
class AutoCfgTest {
    private var root = Path(".")
    private let lines = ArrayList<String>()
    private let variables = HashMap<String, String>()

    @BeforeEach
    func setUp(): Unit {
        root = canonicalize(Directory.createTemp(getTempDirectory()))
        lines.clear()
        variables.clear()
        variables["OUT_DIR"] = root.toString()
        variables["CJPM_CJC"] = findExecutable("cjc").getOrThrow().toString()
        variables["TARGET"] = "x86_64-unknown-linux-gnu"
        variables["HOST"] = variables["TARGET"]
        variables["OPT_LEVEL"] = "0"
        variables["DEBUG"] = "false"
    }

    @AfterEach
    func tearDown(): Unit {
        remove(root, recursive: true)
    }

    private func config(compiler: Compiler, shortCfg!: Bool = false): AutoCfg {
        let sink = lines
        AutoCfg(compiler: compiler, env: BuildEnv(variables), shortCfg: shortCfg,
            directives: Directives({line: String => sink.add(line)}))
    }

    @TestCase
    func cjcFlagsAndVersion(): Unit {
        variables["CJC"] = "unused-cjc"
        let cfg = config(Compiler.Cjc)
        @Expect(cfg.version().contains("Cangjie"))
        @Expect(cfg.probeFlag("-O2", cfg: "optimized"))
        @Expect(!cfg.probeFlag("--no-such-cjc-flag", cfg: "invalid"))
        @Expect(!cfg.probeFlag("--help", cfg: "help"))
        @Expect(lines.toArray(), ["cjpm::cjc-cfg=optimized"])
        @Expect(Directory.readFrom(root).isEmpty())
    }

    @TestCase
    func cjcFeaturesAndShortDirective(): Unit {
        let cfg = config(Compiler.Cjc, shortCfg: true)
        @Expect(cfg.probe("package probe\npublic func f(): ?Int64 { Some(1) }", cfg: "has_option"))
        @Expect(!cfg.probe("package probe\npublic func f(): Missing { 1 }", cfg: "missing"))
        @Expect(lines.toArray(), ["cjpm::cj-cfg=has_option"])
        @Expect(Directory.readFrom(root).isEmpty())
    }

    @TestCase
    func ccFlagsVersionAndFeatures(): Unit {
        variables["CC"] = "unused-cc"
        variables["HOST_CC"] = "cc"
        variables["CFLAGS"] = "-DVALUE=42"
        let cfg = config(Compiler.Cc)
        @Expect(!cfg.version().isEmpty())
        @Expect(cfg.probeFlag("-std=c11"))
        @Expect(!cfg.probeFlag("-fno-such-c-flag", cfg: "invalid"))
        @Expect(cfg.probe("_Static_assert(VALUE == 42, \"value\");", flags: ["-std=c11"], cfg: "has_assert"))
        @Expect(!cfg.probe("#error unsupported", cfg: "unsupported"))
        @Expect(lines.toArray(), ["cjpm::cjc-cfg=has_assert"])
        @Expect(Directory.readFrom(root).isEmpty())
    }

    @TestCase
    func cleanupAfterToolchainError(): Unit {
        variables["CC"] = "no-such-compiler"
        let failure = @AssertThrows(config(Compiler.Cc).probeFlag("-O2", cfg: "fail"))
        @Expect(failure is CcException)
        @Expect(Directory.readFrom(root).isEmpty())
        @Expect(lines.isEmpty())
    }

    @TestCase
    func emitsCfgWithoutProbing(): Unit {
        config(Compiler.Cjc).emitCfg("plain")
        config(Compiler.Cjc).emitCfg("kind", value: "fast")
        config(Compiler.Cjc, shortCfg: true).emitCfg("short")
        @Expect(lines.toArray(), ["cjpm::cjc-cfg=plain", "cjpm::cjc-cfg=kind=fast", "cjpm::cj-cfg=short"])
        lines.clear()
        @Expect(config(Compiler.Cjc).emitFlagCfg("-O2", "has_o2"))
        @Expect(!config(Compiler.Cjc).emitFlagCfg("--no-such-cjc-flag", "never"))
        @Expect(lines.toArray(), ["cjpm::cjc-cfg=has_o2"])
    }

    @TestCase
    func comparesCompilerVersions(): Unit {
        let cfg = config(Compiler.Cjc)
        @Expect(cfg.probeVersion("1.0.0", cfg: "since_1_0"))
        @Expect(!cfg.probeVersion("999.0", cfg: "future"))
        @Expect(lines.toArray(), ["cjpm::cjc-cfg=since_1_0"])
        @Expect(config(Compiler.Cc).probeVersion("1.0"))
        let invalid = @AssertThrows(cfg.probeVersion("new"))
        @Expect(invalid is IllegalArgumentException)
        @Expect(findVersion("Cangjie Compiler: 1.3.0-alpha.20261124 (cjnative)").getOrThrow(), [1, 3, 0])
        @Expect(findVersion("gcc (Ubuntu 13.2.0-23ubuntu4) 13.2.0").getOrThrow(), [13, 2, 0])
        @Expect(findVersion("unknown").isNone())
        @Expect(atLeast([1, 10], [1, 9, 9]))
        @Expect(atLeast([1, 3], [1, 3, 0]))
        @Expect(!atLeast([1, 3, 0], [1, 3, 1]))
    }

    @TestCase
    func probesImportsAndHeaders(): Unit {
        @Expect(config(Compiler.Cjc).probeImport("std.collection.ArrayList", cfg: "has_list"))
        @Expect(!config(Compiler.Cjc).probeImport("std.no_such_package.*", cfg: "missing"))
        @Expect(config(Compiler.Cc).probeImport("stdio.h"))
        @Expect(!config(Compiler.Cc).probeImport("no_such_header.h"))
        @Expect(lines.toArray(), ["cjpm::cjc-cfg=has_list"])
        @Expect(Directory.readFrom(root).isEmpty())
    }
}
