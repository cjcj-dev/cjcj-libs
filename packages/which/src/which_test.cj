package which

import std.env.getTempDirectory
import std.env.{getWorkingDirectory, getVariable}
import std.fs.*
import std.unittest.*
import std.unittest.testmacro.*

private func withTools(test: (Path) -> Unit) {
    let root = Directory.createTemp(getVariable("OUT_DIR") ?? getWorkingDirectory().toString())
    try {
        test(root)
    } finally {
        remove(root, recursive: true)
    }
}

@Test
func missingNames() {
    @Expect(which("").isNone())
    @Expect(which("abc\0def").isNone())
    @Expect(which("no_such_tool", path: None).isNone())
    @Expect(whichAll("no_such_tool", path: "").isEmpty())
}

@When[os != "Windows"]
@Test
func permissionsAndPrecedence() {
    withTools {
        root =>
            let other = root.join("with spaces")
            Directory.create(other)
            let one = root.join("cc")
            let two = other.join("cc")
            File.writeTo(one, [])
            File.writeTo(two, [])
            let path = "${root}:${other}:${root}"
            @Expect(FileInfo(one).setExecutable(false))
            @Expect(FileInfo(two).setExecutable(true))
            @Expect(which("cc", path: path).getOrThrow(), two.toString())
            @Expect(which(one.toString(), path: path).isNone())
            @Expect(which(root.toString()).isNone())
            @Expect(FileInfo(one).setExecutable(true))
            @Expect(whichAll("cc", path: path), [one.toString(), two.toString()])
            @Expect(which(one.toString(), path: None).getOrThrow(), one.toString())
    }
}

@When[os != "Windows"]
@Test
func symlinkAndRelativePaths() {
    withTools {
        root =>
            let tool = root.join("tool")
            let link = root.join("alias")
            File.writeTo(tool, [])
            @Expect(FileInfo(tool).setExecutable(true))
            SymbolicLink.create(link, to: tool)
            @Expect(which(link.toString()).getOrThrow(), link.toString())
            remove(tool)
            @Expect(which(link.toString()).isNone())
    }
    @Expect(which("/bin/sh", path: None).isSome())
    @Expect(which("./cjpm.toml", path: "/bin").isNone())
}

@Test
func windowsPathExtOrder() {
    withTools {
        root =>
            let exe = root.join("tool.EXE").toString()
            let cmd = root.join("tool.CMD").toString()
            File.writeTo(exe, [])
            File.writeTo(cmd, [])
            let path = "\"${root}\";${root}"
            @Expect(search("tool", path, ".CMD;.EXE;.CMD", true, false), [cmd, exe])
            @Expect(search("tool", path, "", true, true), [exe])
            @Expect(search("tool.CMD", path, ".cmd", true, false), [cmd])
            @Expect(search(root.join("tool").toString(), None, ".EXE", true, false), [exe])
            @Expect(search("tool", path, ".BAT", true, false).isEmpty())
            @Expect(search("tool", path, "../bad;.EXE", true, false), [exe])
    }
}

@When[os != "Windows"]
@Test
func emptyPathEntryAndExplicitRelative() {
    let root = Directory.createTemp(getWorkingDirectory())
    try {
        let file = root.join("local_tool")
        File.writeTo(file, [])
        @Expect(FileInfo(file).setExecutable(true))
        let relative = root.fileName + "/local_tool"
        @Expect(which(relative, path: None).getOrThrow(), file.toString())
        @Expect(which("local_tool", path: root.fileName).getOrThrow(), file.toString())
        @Expect(which(relative, path: "unused").getOrThrow(), file.toString())
        let local = File.createTemp(getWorkingDirectory())
        let info = local.info
        local.close()
        try {
            @Expect(info.setExecutable(true))
            @Expect(which(info.name, path: ":/missing").getOrThrow(), info.path.toString())
            @Expect(which(info.name, path: "").getOrThrow(), info.path.toString())
            @Expect(which(info.name, path: None).isNone())
        } finally {
            remove(info.path)
        }
    } finally {
        remove(root, recursive: true)
    }
}

@When[os == "Windows"]
@Test
func hostWindowsExtensions() {
    withTools {
        root =>
            let tool = root.join("driver.exe")
            File.writeTo(tool, [])
            @Expect(which("driver", path: root.toString(), pathExt: ".BAT;.EXE").isSome())
            @Expect(which(tool.toString(), path: None, pathExt: ".EXE").getOrThrow(), tool.toString())
            @Expect(which("driver", path: root.toString(), pathExt: ".CMD").isNone())
    }
}

@Test
func searchesFromAnExplicitDirectory() {
    let root = canonicalize(Directory.createTemp(getTempDirectory()))
    try {
        for (dir in ["bin", "alt"]) {
            Directory.create(root.join(dir))
            let tool = root.join(dir).join("o152tool")
            File.writeTo(tool, "#!/bin/sh\n".toArray())
            FileInfo(tool).setExecutable(true)
        }
        let cwd = root.toString()
        let direct = whichIn("./bin/o152tool", None, cwd).getOrThrow()
        @Expect(canonicalize(direct), root.join("bin/o152tool"))
        let onPath = whichIn("o152tool", "missing:alt:bin", cwd).getOrThrow()
        @Expect(canonicalize(onPath), root.join("alt/o152tool"))
        @Expect(whichAllIn("o152tool", "missing:alt:bin", cwd).size, 2)
        @Expect(whichIn("bin", ".", cwd).isNone())
        @Expect(whichIn("./bin/o152tool", None, root.join("alt").toString()).isNone())
    } finally {
        remove(root, recursive: true)
    }
}
