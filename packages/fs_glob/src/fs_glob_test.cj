package fs_glob

import build_env.Directives
import std.collection.*
import std.env.{getTempDirectory}
import std.fs.*
import std.unittest.*
import std.unittest.testmacro.*

private func read(path: Path): String {
    String.fromUtf8(File.readFrom(path))
}

@Test
class GlobMatchTest {
    @TestCase[row in [
        ("src/*.c", "src/a.c", true),
        ("src/*.c", "src/sub/a.c", false),
        ("src/**/*.c", "src/a.c", true),
        ("src/**/*.c", "src/x/y/a.c", true),
        ("**", "a/b", true),
        ("**/b/**/c", "a/b/c", true),
        ("a?c", "abc", true),
        ("a?c", "a中c", true),
        ("a?c", "ac", false),
        ("[a-c]1", "b1", true),
        ("[!a-c]1", "b1", false),
        ("[]]", "]", true),
        ("*.{c,cc,cpp}", "x.cc", true),
        ("{src,lib}/{a,b{1,2}}.c", "lib/b2.c", true),
        ("{src,lib}/{a,b{1,2}}.c", "lib/b.c", false),
        ("*a*b*", "xxaxxbxx", true),
        ("./src/a.c", "src/a.c", true),
        ("[^a-c]1", "b1", false),
        ("[^a-c]1", "d1", true),
        ("[a^]", "^", true),
        ("[a-]", "-", true),
        ("[一-三]x", "三x", true),
        ("[一-三]x", "乙x", false),
        ("[丁]", "丂", false),
        ("a\\*b", "a*b", true),
        ("a\\*b", "axb", false),
        ("\\**", "*ab", true),
        ("[\\]a]", "]", true),
        ("\\{a,b\\}", "{a,b}", true),
        ("{a\\,b,c}", "a,b", true),
        ("[{]x", "{x", true)
    ]]
    func matches(row: (String, String, Bool)): Unit {
        @Expect(globMatches(row[0], row[1]), row[2])
    }

    @TestCase
    func rejectsMalformedPatterns(): Unit {
        for (pattern in ["", "/abs/*.c", "../*.c", "a**b", "[ab", "{a,b", "a}", "a\\"]) {
            let invalid = @AssertThrows(globMatches(pattern, "x"))
            @Expect(invalid is GlobException)
        }
    }
}

@Test
class GlobWalkTest {
    private var root = Path(".")

    @BeforeEach
    func setUp(): Unit {
        root = canonicalize(Directory.createTemp(getTempDirectory()))
        for (name in ["src/b.c", "src/a.c", "src/sub/d.c", "src/a*.h"]) {
            let file = root.join(name)
            ensureDir(file.parent)
            File.writeTo(file, [])
        }
    }

    @AfterEach
    func tearDown(): Unit {
        remove(root, recursive: true)
    }

    @TestCase
    func absolutePatterns(): Unit {
        @Expect(glob("${root}/src/*.c"), [root.join("src/a.c"), root.join("src/b.c")])
        @Expect(glob("${root}/src/a.c"), [root.join("src/a.c")])
        @Expect(glob("${root}/{src,src}/b.c"), [root.join("src/b.c")])
        @Expect(glob("${root}/src/sub/../*.c").size, 2)
        @Expect(glob("${root}/missing/*.c").isEmpty())
        @Expect(glob("${root}/src/a\\*.h"), [root.join("src/a*.h")])
        let empty = @AssertThrows(glob(""))
        @Expect(empty is GlobException)
    }

    @TestCase
    func skipsWhatCannotBeRead(): Unit {
        SymbolicLink.create(root.join("src/dangling.c"), to: root.join("nowhere.c"))
        SymbolicLink.create(root.join("src/loop.c"), to: root.join("src/loop.c"))
        SymbolicLink.create(root.join("src/up"), to: root)
        SymbolicLink.create(root.join("src/link.c"), to: root.join("src/a.c"))
        SymbolicLink.create(root.join("linked"), to: root.join("src"))
        @Expect(glob(root, "src/*.c"), [root.join("src/a.c"), root.join("src/b.c"), root.join("src/link.c")])
        @Expect(glob(root, "**/d.c"), [root.join("src/sub/d.c")])
        @Expect(glob("${root}/linked/sub/*.c"), [root.join("linked/sub/d.c")])
        @Expect(glob(root.join("src/a.c"), "*").isEmpty())
    }

    @TestCase
    func matchesAbsolutePathsOnlyWithAbsolutePatterns(): Unit {
        @Expect(matchPattern("/a/**/*.c", "/a/b/x.c"))
        @Expect(matchPattern("/a/*.c", Path("/a/x.c")))
        @Expect(!matchPattern("a/*.c", "/a/x.c"))
        @Expect(!matchPattern("/a/*.c", "a/x.c"))
        @Expect(matchPattern("a/*.c", "./a/x.c"))
    }

    @TestCase
    func emitsOneDirectivePerFile(): Unit {
        let lines = ArrayList<String>()
        let directives = Directives({line: String => lines.add(line)})
        let files = emitRerunIfChanged(root, "src/*.c", directives: directives)
        @Expect(files.size, 2)
        @Expect(lines.toArray(), ["cjpm::rerun-if-changed=${root}/src/a.c", "cjpm::rerun-if-changed=${root}/src/b.c"])
        @Expect(emitRerunIfChanged("${root}/src/sub/*.c", directives: directives), [root.join("src/sub/d.c")])
    }
}

@Test
class FilesTest {
    private var root = Path(".")

    @BeforeEach
    func setUp(): Unit {
        root = canonicalize(Directory.createTemp(getTempDirectory()))
        for (name in ["src/b.c", "src/a.c", "src/a.h", "src/deep/er/c.c", "other/d.c"]) {
            atomicWrite(root.join(name), name)
        }
    }

    @AfterEach
    func tearDown(): Unit {
        remove(root, recursive: true)
    }

    @TestCase
    func listsFilesInOrder(): Unit {
        @Expect(glob(root, "src/**/*.c"), ["src/a.c", "src/b.c", "src/deep/er/c.c"] |>
            map {p: String => root.join(p)} |> collectArray)
        @Expect(glob(root, "src/*").size, 3)
        @Expect(glob(root, "{src,src}/a.c").size, 1)
        @Expect(glob(root.join("missing"), "*").size, 0)
    }

    @TestCase
    func doesNotFollowDirectoryLinks(): Unit {
        SymbolicLink.create(root.join("src/loop"), to: root.join("src"))
        SymbolicLink.create(root.join("src/link.c"), to: root.join("other/d.c"))
        @Expect(glob(root, "src/**/*.c").size, 4)
        @Expect(glob(root, "src/loop").size, 0)
    }

    @TestCase
    func writesAtomically(): Unit {
        let path = root.join("new/dir/file.txt")
        atomicWrite(path, "one")
        atomicWrite(path, "two")
        @Expect(read(path), "two")
        @Expect(Directory.readFrom(path.parent).size, 1)
        @Expect(writeIfChanged(path, "two"), false)
        @Expect(writeIfChanged(path, "three"), true)
        @Expect(read(path), "three")
    }

    @TestCase
    func copiesOnlyWhenContentDiffers(): Unit {
        let source = root.join("src/a.c")
        let copy = root.join("out/a.c")
        FileInfo(source).setExecutable(true)
        @Expect(copyIfChanged(source, to: copy), true)
        @Expect(FileInfo(copy).canExecute(), true)
        @Expect(copyIfChanged(source, to: copy), false)
        File.writeTo(source, "changed".toArray())
        @Expect(copyIfChanged(source, to: copy), true)
        @Expect(read(copy), "changed")
        let missing = @AssertThrows(copyIfChanged(root.join("none"), to: copy))
        @Expect(missing is FSException)
    }

    @TestCase
    func stagesWithRelativePaths(): Unit {
        let staged = stageFiles(root.join("src"), "**/*.c", to: root.join("stage"))
        @Expect(staged, ["a.c", "b.c", "deep/er/c.c"] |> map {p: String => root.join("stage").join(p)} |> collectArray)
        @Expect(read(staged[2]), "src/deep/er/c.c")
    }

    @TestCase
    func stagingDistinguishesMissingPathsFromErrors(): Unit {
        let source = root.join("src")
        let stage = root.join("stage")
        @Expect(stageFiles(root.join("missing"), "*", to: stage).isEmpty())
        SymbolicLink.create(source.join("missing.c"), to: root.join("absent"))
        @Expect(stageFiles(source, "missing.c", to: stage).isEmpty())
        let invalid = @AssertThrows(stageFiles(source.join("a.c"), "*", to: stage))
        @Expect(invalid is FSException)
        let loop = source.join("loop.c")
        SymbolicLink.create(loop, to: loop)
        @Expect(glob(source, "*.c").size, 2)
        let error = @AssertThrows(stageFiles(source, "*.c", to: stage))
        @Expect(error is FSException)
        @Expect(error.message.contains("loop.c"))
        @Expect(!exists(stage))
    }

    @TestCase
    func stagingReportsUnreadableSubtrees(): Unit {
        let source = root.join("src")
        let subtree = source.join("deep")
        let info = FileInfo(subtree)
        try {
            info.setReadable(false)
            // Privileged processes can still list a directory without read permission.
            try {
                Directory.readFrom(subtree)
            } catch (_: FSException) {
                @Expect(glob(source, "**/*.c").size, 2)
                let error = @AssertThrows(stageFiles(source, "**/*.c", to: root.join("stage")))
                @Expect(error is FSException)
                @Expect(error.message.contains("deep"))
                @Expect(!exists(root.join("stage")))
            }
        } finally {
            info.setReadable(true)
        }
    }

    @TestCase
    func ensuresDirectories(): Unit {
        @Expect(exists(ensureDir(root.join("x/y/z"))), true)
        ensureDir(root.join("x/y/z"))
        let notDir = @AssertThrows(ensureDir(root.join("src/a.c")))
        @Expect(notDir is FSException)
    }
}
