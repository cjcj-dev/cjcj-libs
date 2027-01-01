package which

import std.collection.{ArrayList, HashSet}
import std.env.{getVariable, getWorkingDirectory}
import std.fs.{FileInfo, Path, FSException, canonicalize, exists}

@When[os == "Windows"]
private let windowsHost = true
@When[os != "Windows"]
private let windowsHost = false

// Some SDKs check only the owner bit in FileInfo.canExecute. Keep the
// caller-aware POSIX check without depending on deprecated std.posix.
@When[os == "Linux" || os == "macOS" || os == "iOS"]
foreign func access(path: CString, mode: Int32): Int32

@When[os == "Linux" || os == "macOS" || os == "iOS"]
private func canRun(info: FileInfo): Bool {
    let xOk: Int32 = 1
    unsafe {
        let path = LibC.mallocCString(info.path.toString())
        try {
            access(path, xOk) == 0
        } finally {
            LibC.free(path)
        }
    }
}

@When[os != "Linux" && os != "macOS" && os != "iOS"]
private func canRun(info: FileInfo): Bool {
    info.canExecute()
}

private func executable(path: String, windows: Bool): Bool {
    try {
        if (!exists(path)) {
            return false
        }
        // isRegular uses lstat on POSIX. Check the destination but retain the
        // original spelling, since tools may dispatch by argv[0].
        let info = FileInfo(canonicalize(path))
        return info.isRegular() && (windows || canRun(info))
    } catch (_: FSException) {
        return false
    } catch (_: IllegalArgumentException) {
        return false
    }
}

private func extensions(name: String, pathExt: String): Array<String> {
    let suffixes = ArrayList<String>()
    let lower = name.toAsciiLower()
    let list = if (pathExt.isEmpty()) {
        ".COM;.EXE;.BAT;.CMD"
    } else {
        pathExt
    }
    for (s in list.split(";")) {
        let ext = s.trimAscii()
        if (ext.size < 2 || !ext.startsWith(".") || ext.contains("/") || ext.contains("\\") || ext.contains("\0") ||
            ext.contains(":")) {
            continue
        }
        if (lower.endsWith(ext.toAsciiLower())) {
            return [""]
        }
        suffixes.add(ext)
    }
    return suffixes.toArray()
}

internal func search(name: String, path: ?String, pathExt: String, windows: Bool, first: Bool): Array<String> {
    if (name.isEmpty() || name.contains("\0") || name.endsWith("/") || (windows && name.endsWith("\\"))) {
        return []
    }
    let explicit = name.contains("/") || (windows && (name.contains("\\") || name.contains(":")))
    let dirs = if (explicit) {
        [""]
    } else if (let Some(value) <- path) {
        if (value.isEmpty()) {
            [""]
        } else {
            value.split(if (windows) {
                ";"
            } else {
                ":"
            })
        }
    } else {
        return []
    }
    let suffixes = if (windows) {
        extensions(name, pathExt)
    } else {
        [""]
    }
    let found = ArrayList<String>()
    let visited = HashSet<String>()
    for (entry in dirs) {
        var dir = entry
        if (dir.contains("\0")) {
            continue
        }
        if (windows && dir.size >= 2 && dir.startsWith("\"") && dir.endsWith("\"")) {
            dir = dir[1..dir.size - 1]
        }
        if (windows && !explicit && dir.isEmpty()) {
            continue
        }
        let base = if (dir.isEmpty()) {
            Path(name)
        } else {
            Path(dir).join(name)
        }
        let full = if (base.isAbsolute()) {
            base
        } else {
            getWorkingDirectory().join(base)
        }
        for (ext in suffixes) {
            let candidate = full.toString() + ext
            let key = if (windows) {
                candidate.toAsciiLower()
            } else {
                candidate
            }
            if (visited.add(key) && executable(candidate, windows)) {
                found.add(candidate)
                if (first) {
                    return found.toArray()
                }
            }
        }
    }
    return found.toArray()
}

// A missing PATH still permits explicit paths. No implicit cwd search on Windows.
public func which(name: String, path!: ?String = getVariable("PATH"),
    pathExt!: String = getVariable("PATHEXT") ?? ""): ?String {
    let found = search(name, path, pathExt, windowsHost, true)
    return if (found.isEmpty()) {
        None
    } else {
        Some(found[0])
    }
}

public func whichAll(name: String, path!: ?String = getVariable("PATH"),
    pathExt!: String = getVariable("PATHEXT") ?? ""): Array<String> {
    return search(name, path, pathExt, windowsHost, false)
}
