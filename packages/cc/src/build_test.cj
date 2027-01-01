package cc

import build_env.*
import std.collection.*
import std.env.{getTempDirectory, getVariable}
import std.fs.*
import std.unittest.*
import std.unittest.testmacro.*

private const LINUX: String = "x86_64-unknown-linux-gnu"
private const MINGW: String = "x86_64-w64-mingw32"

/** A package directory with sources, an output directory and captured directives. */
private class Fixture {
    let root: Path
    let out: Path
    let lines = ArrayList<String>()
    let variables = HashMap<String, String>()

    init() {
        root = canonicalize(Directory.createTemp(getTempDirectory()))
        out = root.join("out")
        for ((name, value) in [
            ("PATH", getVariable("PATH") ?? ""),
            ("OUT_DIR", out.toString()),
            ("CJPM_MANIFEST_DIR", root.toString()),
            ("TARGET", LINUX),
            ("HOST", LINUX),
            ("NUM_JOBS", "4"),
            ("OPT_LEVEL", "2"),
            ("DEBUG", "false")
        ]) {
            variables[name] = value
        }
        write("include/demo.h", "#define DEMO_BASE 40\nint demo_answer(void);\n")
        write("src/demo.c", "#include \"demo.h\"\nint demo_answer(void) { return DEMO_BASE + DEMO_EXTRA; }\n")
    }

    func write(name: String, text: String): Unit {
        let path = root.join(name)
        if (!exists(path.parent)) {
            Directory.create(path.parent, recursive: true)
        }
        File.writeTo(path, text.toArray())
    }

    func build(): Build {
        let sink = lines
        Build(BuildEnv(variables), directives: Directives({line: String => sink.add(line)}))
    }

    func demo(): Build {
        build().file("src/demo.c").include("include").define("DEMO_EXTRA", "2")
    }

    /** A compiler that records each `-c` invocation in `calls`. */
    func countingCompiler(): Path {
        write("bin/counting-cc", "#!/bin/sh\nfor a in \"$@\"; do [ \"$a\" = -c ] && echo x >> ${root}/calls; done\n" +
            "exec cc \"$@\"\n")
        let path = root.join("bin/counting-cc")
        FileInfo(path).setExecutable(true)
        path
    }

    func takeCalls(): Int64 {
        let log = root.join("calls")
        if (!exists(log)) {
            return 0
        }
        let count = String.fromUtf8(File.readFrom(log)).split("\n", removeEmpty: true).size
        remove(log)
        count
    }

    func dispose(): Unit {
        remove(root, recursive: true)
    }
}

private func output(program: String, arguments: Array<String>): String {
    let result = runCommand(program, arguments)
    if (!result.success) {
        throw Exception("${describeCommand(program, arguments)}: ${result.stderr}")
    }
    result.stdout
}

private func members(library: Path): Array<String> {
    output("ar", ["t", library.toString()]).split("\n", removeEmpty: true)
}

private func failure(result: CompileResult): String {
    match (result) {
        case Failed(e) => e.message
        case Compiled(path) => throw Exception("unexpectedly built ${path}")
    }
}

@Test
class BuildTest {
    private var fixture = Fixture()

    @BeforeEach
    func setUp(): Unit {
        fixture.dispose()
        fixture = Fixture()
    }

    @AfterAll
    func tearDown(): Unit {
        fixture.dispose()
    }

    @TestCase
    func buildsALibraryThatLinksAndRuns(): Unit {
        let library = fixture.demo().compile("demo")
        @Expect(library, fixture.out.join("libdemo.a"))
        let names = members(library)
        @Expect(names.size, 1)
        @Expect(names[0].endsWith("-demo.c.o"), true)
        @Expect(output("nm", ["-g", "--defined-only", library.toString()]).contains(" T demo_answer"), true)

        fixture.write("main.c", "int demo_answer(void);\nint main(void) { return demo_answer(); }\n")
        let program = fixture.root.join("main")
        output("cc", [fixture.root.join("main.c").toString(), "-L${fixture.out}", "-ldemo", "-o", program.toString()])
        @Expect(runCommand(program.toString(), []).exitCode, 42)
    }

    @TestCase
    func printsLinkAndRerunDirectives(): Unit {
        fixture.demo().compile("demo")
        @Expect(fixture.lines.toArray()[0..3], [
            "cjpm::link-search=native=${fixture.out}",
            "cjpm::link-lib=static=demo",
            "cjpm::rerun-if-changed=src/demo.c"
        ])
        @Expect(fixture.lines.contains("cjpm::rerun-if-changed=${fixture.root}/include/demo.h"))
        @Expect(fixture.lines.contains("cjpm::rerun-if-env-changed=CC"), true)
        @Expect(fixture.lines.contains("cjpm::rerun-if-env-changed=CFLAGS"), true)
        fixture.lines.clear()
        fixture.demo().cjpmMetadata(false).compile("demo")
        fixture.demo().cargoMetadata(false).compile("demo")
        @Expect(fixture.lines.size, 0)
    }

    @TestCase
    func recompilesOnlyWhatChanged(): Unit {
        fixture.write("src/other.c", "int other(void) { return 1; }\n")
        let compiler = fixture.countingCompiler()
        func run(extra: String): Int64 {
            fixture.demo().file("src/other.c").define("DEMO_EXTRA2", extra).compiler(compiler).compile("demo")
            fixture.takeCalls()
        }
        @Expect(run("1"), 2)
        @Expect(run("1"), 0)
        // Same content with a new timestamp is not a change.
        fixture.write("src/other.c", "int other(void) { return 1; }\n")
        @Expect(run("1"), 0)
        fixture.write("include/demo.h", "#define DEMO_BASE 41\nint demo_answer(void);\n")
        @Expect(run("1"), 1)
        @Expect(run("2"), 2)
        @Expect(run("2"), 0)
    }

    @TestCase
    func preservesEnvironmentFlagBoundaries(): Unit {
        fixture.variables["CFLAGS"] = "-I'include dir'\t-DNAME=\"two words\" #literal"
        let args = fixture.demo().getCompiler().args
        @Expect(args[args.size - 3..], ["-Iinclude dir", "-DNAME=two words", "#literal"])
        fixture.variables["CFLAGS"] = "-DNAME='open"
        let malformed = @AssertThrows(fixture.demo().getCompiler())
        @Expect(malformed is CcException)
        @Expect(malformed.message.contains("CFLAGS"))
    }

    @TestCase
    func tracksSystemHeaderChanges(): Unit {
        let compiler = fixture.countingCompiler()
        func run(): Int64 {
            fixture.build().file("src/demo.c").define("DEMO_EXTRA", "2").flag("-isystem${fixture.root}/include")
                .compiler(compiler).compile("demo")
            fixture.takeCalls()
        }
        @Expect(run(), 1)
        @Expect(run(), 0)
        fixture.write("include/demo.h", "#define DEMO_BASE 7\n")
        @Expect(run(), 1)
    }

    @TestCase
    func requiresFreshReadableDependencies(): Unit {
        let compiler = fixture.countingCompiler()
        let library = fixture.demo().compiler(compiler).compile("demo")
        let object = fixture.out.join(members(library)[0])
        let depfile = Path("${object}.d")
        let record = Path("${object}.inputs")
        @Expect(fixture.takeCalls(), 1)
        remove(depfile)
        fixture.demo().compiler(compiler).compile("demo")
        @Expect(fixture.takeCalls(), 1)

        // Redirect -MF without touching the old depfile. It must not survive a rebuild.
        fixture.write("bin/counting-cc", "#!/bin/sh\ncase \" $* \" in\n" +
            "  *' -c '*) exec cc \"$@\" -MF '${fixture.out}/other.d';;\nesac\nexec cc \"$@\"\n")
        FileInfo(compiler).setExecutable(true)
        fixture.demo().compiler(compiler).compile("demo")
        @Expect(!exists(depfile))
        @Expect(!exists(record))

        for ((action, value) in [("rm -f", 10), ("chmod 000", 20), (": >", 30)]) {
            fixture.write("bin/counting-cc", "#!/bin/sh\ncc \"$@\" || exit 1\n" +
                "case \" $* \" in *' -c '*) ${action} '${depfile}';; esac\n")
            FileInfo(compiler).setExecutable(true)
            fixture.demo().compiler(compiler).compile("demo")
            @Expect(!exists(record))
            let old = File.readFrom(library)
            fixture.write("include/demo.h", "#define DEMO_BASE ${value}\n")
            fixture.demo().compiler(compiler).compile("demo")
            @Expect(!exists(record))
            @Expect(File.readFrom(library) != old)
        }
    }

    @TestCase
    func rebuildsAssemblyIncludes(): Unit {
        for (extension in ["s", "S"]) {
            let source = "src/asm.${extension}"
            fixture.write(source, ".include \"${fixture.root}/value.inc\"\n")
            fixture.write("value.inc", ".byte 1\n")
            let library = fixture.build().file(source).compile("asm")
            let old = File.readFrom(library)
            fixture.write("value.inc", ".byte 2\n")
            fixture.build().file(source).compile("asm")
            @Expect(File.readFrom(library) != old)
        }
    }

    @TestCase
    func invalidatesReplacedToolsAtTheSamePath(): Unit {
        let compiler = fixture.countingCompiler()
        let archiver = fixture.root.join("bin/test-ar")
        func installArchiver(message: String): Unit {
            fixture.write("bin/test-ar", "#!/bin/sh\necho ${message} >> '${fixture.root}/calls'\nexec ar \"$@\"\n")
            FileInfo(archiver).setExecutable(true)
        }
        func run(): Int64 {
            fixture.demo().compiler(compiler).archiver(archiver).compile("demo")
            fixture.takeCalls()
        }
        installArchiver("first")
        @Expect(run(), 3)
        @Expect(run(), 0)
        installArchiver("other")
        @Expect(run(), 2)
        fixture.write("bin/counting-cc", "#!/bin/sh\nexec cc -DREPLACED \"$@\"\n")
        FileInfo(compiler).setExecutable(true)
        @Expect(run(), 2)
    }

    @TestCase
    func rebuildsTheArchiveWhenItsMembersChange(): Unit {
        fixture.write("src/other.c", "int other(void) { return 1; }\n")
        @Expect(members(fixture.demo().file("src/other.c").compile("demo")).size, 2)
        let library = fixture.demo().compile("demo")
        @Expect(members(library).size, 1)
        remove(library)
        @Expect(members(fixture.demo().compile("demo")).size, 1)
    }

    @TestCase
    func compilesManyFilesWithEqualNamesInParallel(): Unit {
        let files = ArrayList<String>()
        for (i in 0..130) {
            fixture.write("gen/d${i}/unit.c", "int unit_${i}(void) { return ${i}; }\n")
            files.add("gen/d${i}/unit.c")
        }
        let library = fixture.build().files(files).file("gen/d0/unit.c").compile("many")
        @Expect(members(library).size, 130)
        @Expect(output("nm", ["-g", "--defined-only", library.toString()]).contains(" T unit_129"), true)
    }

    @TestCase
    func compilesCppAndAssembly(): Unit {
        fixture.write("src/a.cpp", "#include <string>\n" +
            "extern \"C\" int len() { return std::string(\"abc\").size(); }\n")
        fixture.write("src/b.S", "#define NAME asm_value\n.globl NAME\nNAME:\n ret\n" +
            ".section .note.GNU-stack,\"\",%progbits\n")
        let library = fixture.build().cpp(true).std("c++17").warningsIntoErrors(true)
            .files(["src/a.cpp", "src/b.S"]).compile("mixed")
        @Expect(output("nm", [library.toString()]).contains("T asm_value"), true)
        @Expect(fixture.lines.contains("cjpm::link-lib=stdc++"), true)
        fixture.lines.clear()
        fixture.build().cpp(true).cppLinkStdlib("").file("src/a.cpp").compile("plain")
        @Expect(fixture.lines.contains("cjpm::link-lib=stdc++"), false)
    }

    @TestCase
    func reportsCompilerErrors(): Unit {
        fixture.write("src/bad.c", "int broken( {\n")
        let message = failure(fixture.build().file("src/bad.c").tryCompile("bad"))
        @Expect(message.contains("bad.c:1"), true)
        @Expect(fixture.lines.size, 0)
        @Expect(exists(fixture.out.join("libbad.a")), false)
        let compileError = @AssertThrows(fixture.build().file("src/bad.c").compile("bad"))
        @Expect(compileError is CcException)
        @Expect(fixture.lines[0].startsWith("cjpm::error=compiling"), true)
    }

    @TestCase
    func rejectsInvalidRequests(): Unit {
        @Expect(failure(fixture.build().tryCompile("x")).contains("no source files"), true)
        @Expect(failure(fixture.build().file("src/none.c").tryCompile("x")).contains("does not exist"), true)
        @Expect(failure(fixture.demo().tryCompile("a/b")).contains("not a library name"), true)
        @Expect(failure(fixture.demo().optLevel("9").tryCompile("x")).contains("optimization level"), true)
        @Expect(failure(fixture.demo().compiler("no-such-cc").tryCompile("x")).contains("no-such-cc"), true)
        @Expect(failure(fixture.demo().target("x86_64-pc-windows-msvc").tryCompile("x")).contains("MSVC"), true)
        fixture.variables.remove("TARGET")
        @Expect(failure(fixture.demo().tryCompile("x")).contains("`TARGET` is not set"), true)
    }

    @TestCase
    func forwardsWarningsAndCanRejectThem(): Unit {
        fixture.write("src/warn.c", "int f(void) { int unused; return 0; }\n")
        fixture.build().file("src/warn.c").compile("warn")
        let forwarded = fixture.lines |> any {l: String => l.startsWith("cjpm::warning=") && l.contains("unused")}
        @Expect(forwarded, true)
        let message = failure(fixture.build().file("src/warn.c").warningsIntoErrors(true).tryCompile("warn"))
        @Expect(message.contains("unused"), true)
        match (fixture.build().file("src/warn.c").warnings(false).extraWarnings(false).warningsIntoErrors(true)
            .tryCompile("quiet")) {
            case Compiled(_) => ()
            case Failed(e) => throw e
        }
    }

    @TestCase
    func computesFlags(): Unit {
        let args = fixture.demo().std("c11").optLevel(3).debug(true).flag("-fno-common")
            .flagIfSupported("-Wno-unused-parameter").flagIfSupported("-fno-such-flag-at-all").getCompiler().args
        for (expected in ["-O3", "-g", "-fPIC", "-std=c11", "-Wall", "-Wextra", "-DDEMO_EXTRA=2", "-fno-common",
            "-Wno-unused-parameter"]) {
            @Expect(args.contains(expected), true)
        }
        @Expect(args.contains("-fno-such-flag-at-all"), false)
        @Expect(args.contains("-static"), false)
        @Expect(fixture.demo().staticCrt(true).pic(false).getCompiler().args.contains("-static"), true)
        @Expect(fixture.demo().pic(false).getCompiler().args.contains("-fPIC"), false)
        @Expect(fixture.demo().isFlagSupported("-Wstrict-prototypes"), true)
    }

    @TestCase
    func appliesEnvironmentFlagsLast(): Unit {
        fixture.variables["CFLAGS"] = "-O1  -DFROM_ENV"
        let args = fixture.demo().getCompiler().args
        @Expect(args[args.size - 2..], ["-O1", "-DFROM_ENV"])
        @Expect(args.contains("-Wall"), false)
        fixture.variables["CFLAGS_x86_64_unknown_linux_gnu"] = "-Os"
        @Expect(fixture.demo().getCompiler().args.contains("-DFROM_ENV"), false)
    }

    @TestCase
    func crossCompilesForMinGW(): Unit {
        if (findExecutable("x86_64-w64-mingw32-gcc").isNone()) {
            return
        }
        fixture.variables["TARGET"] = MINGW
        let build = fixture.demo()
        @Expect(build.getCompiler().path.fileName, "x86_64-w64-mingw32-gcc")
        @Expect(build.getCompiler().args.contains("-fPIC"), false)
        let library = build.compile("demo")
        let object = members(library)[0]
        let header = File.readFrom(fixture.out.join(object))
        // COFF machine type of x86-64, little endian
        @Expect(header[0], 0x64u8)
        @Expect(header[1], 0x86u8)
    }

    @TestCase
    func runsCompilersConcurrently(): Unit {
        fixture.write("src/other.c", "int other(void) { return 1; }\n")
        // Each compilation waits until a second one has started, and fails if that never happens.
        fixture.write("bin/meeting-cc", "#!/bin/sh\ncase \" $* \" in *\" -c \"*)\n  : > ${fixture.root}/started.$$\n" +
            "  for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do\n" +
            "    [ $(ls ${fixture.root} | grep -c started) -ge 2 ] && exec cc \"$@\"\n    sleep 0.1\n  done\n" +
            "  echo alone >&2; exit 1;;\nesac\nexec cc \"$@\"\n")
        let compiler = fixture.root.join("bin/meeting-cc")
        FileInfo(compiler).setExecutable(true)
        fixture.variables["NUM_JOBS"] = "1"
        let message = failure(fixture.demo().file("src/other.c").compiler(compiler).tryCompile("demo"))
        @Expect(message.contains("alone"), true)
        for (entry in Directory.readFrom(fixture.root)) {
            if (entry.name.startsWith("started")) {
                remove(entry.path)
            }
        }
        fixture.variables["NUM_JOBS"] = "2"
        @Expect(members(fixture.demo().file("src/other.c").compiler(compiler).compile("demo")).size, 2)
    }

    @TestCase
    func usesClangWithAnExplicitTarget(): Unit {
        if (findExecutable("clang").isNone()) {
            return
        }
        let tool = fixture.demo().compiler("clang").target("aarch64-unknown-linux-gnu").getCompiler()
        @Expect(tool.family, ToolFamily.Clang)
        @Expect(tool.targetArgs, ["--target=aarch64-unknown-linux-gnu"])
        let library = fixture.demo().compiler("clang").target("aarch64-unknown-linux-gnu").compile("arm")
        let object = File.readFrom(fixture.out.join(members(library)[0]))
        @Expect(object[18], 0xB7u8) // e_machine of AArch64
        @Expect(fixture.demo().compiler("clang").optLevel("z").getCompiler().args.contains("-Oz"), true)
    }

    @TestCase
    func passesAssemblerOptionsToAssembly(): Unit {
        fixture.write("src/limit.S", ".if LIMIT != 3\n.error \"LIMIT is not set\"\n.endif\n.globl limit_value\n" +
            "limit_value:\n ret\n")
        let library = fixture.demo().file("src/limit.S").flag("-Wa,--defsym,LIMIT=3").compile("limit")
        @Expect(exists(library))
    }

    @TestCase
    func acceptsObjectPathsAsText(): Unit {
        let object = fixture.root.join("extra.o")
        let source = fixture.root.join("extra.c")
        fixture.write("extra.c", "int extra(void) { return 1; }\n")
        @Expect(runCommand("cc", ["-c", source.toString(), "-o", object.toString()]).success)
        let library = fixture.demo().object(object.toString()).emitMetadata(false).compile("extra")
        @Expect(members(library).contains("extra.o"))
    }

    @TestCase
    func staticFlagMatchesStaticCrt(): Unit {
        @Expect(fixture.demo().staticFlag(true).pic(false).getCompiler().args.contains("-static"))
        @Expect(!fixture.demo().staticFlag(false).getCompiler().args.contains("-static"))
    }
}
