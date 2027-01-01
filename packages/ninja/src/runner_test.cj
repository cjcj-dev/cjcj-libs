package ninja

import build_env.*
import std.collection.HashMap
import std.env.getTempDirectory
import std.fs.*
import std.unittest.*
import std.unittest.testmacro.*

@Test
class RunnerTest {
    private var root = Path(".")
    private let variables = HashMap<String, String>()

    @BeforeEach
    func setUp(): Unit {
        root = canonicalize(Directory.createTemp(getTempDirectory()))
        variables.clear()
        variables["CJPM_MANIFEST_DIR"] = root.toString()
        variables["NUM_JOBS"] = "3"
    }

    @AfterEach
    func tearDown(): Unit {
        remove(root, recursive: true)
    }

    private func runner(tool: Tool): Runner {
        Runner(tool: tool, env: BuildEnv(variables))
    }

    @TestCase
    func forwardsJobsAndArguments(): Unit {
        variables["NINJA"] = "/usr/bin/printf"
        let tool = runner(Tool.Ninja).program("/bin/echo").arg("-v").target("one").target("two")
        @Expect(tool.run().stdout, "-j3 -v one two\n")
        @Expect(tool.jobs(5).run().stdout, "-j5 -v one two\n")
        variables.remove("NUM_JOBS")
        @Expect(runner(Tool.Make).program("/bin/echo").run().stdout, "-j1\n")
    }

    @TestCase
    func nmakeOmitsJobsAndPreservesBoundaries(): Unit {
        variables["NMAKE"] = "/usr/bin/printf"
        let result = runner(Tool.NMake).arg("%s\\n").arg("/NOLOGO").target("two words").target("a;b").run()
        @Expect(result.stdout, "/NOLOGO\ntwo words\na;b\n")
    }

    @TestCase
    func rejectsInvalidOptions(): Unit {
        variables["NUM_JOBS"] = "0"
        let invalid = @AssertThrows(runner(Tool.Ninja).run())
        @Expect(invalid is BuildEnvException)
        let _ = @ExpectThrows[IllegalArgumentException](runner(Tool.Make).jobs(-1))
        let _ = @ExpectThrows[IllegalArgumentException](runner(Tool.Make).target("-i"))
    }

    @TestCase
    func runsMakeAndReportsFailure(): Unit {
        let dir = root.join("my project")
        Directory.create(dir)
        File.writeTo(dir.join("Makefile"), ("all:\n\t@exit 1\nselected:\n\t@echo \"$(MESSAGE)\"\n" +
            "fail:\n\t@echo failed >&2; exit 2\n").toArray())
        let make = runner(Tool.Make).dir("my project").env("MESSAGE", "from make")
        @Expect(make.target("selected").run().stdout.trimAscii(), "from make")
        let failure = @AssertThrows(runner(Tool.Make).dir(dir.toString()).target("fail").run())
        @Expect(failure is BuildException)
        @Expect(failure.message.contains("failed"))
    }

    @TestCase
    func buildsNinjaTarget(): Unit {
        if (findExecutable("ninja").isNone()) {
            return
        }
        File.writeTo(root.join("build.ninja"), ("rule generate\n  command = echo $$MESSAGE > $out\n" +
            "build first: generate\nbuild second: generate\n").toArray())
        runner(Tool.Ninja).target("second").env("MESSAGE", "from-ninja").run()
        @Expect(!exists(root.join("first")))
        @Expect(String.fromUtf8(File.readFrom(root.join("second"))).trimAscii(), "from-ninja")
    }
}
