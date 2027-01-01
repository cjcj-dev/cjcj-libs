package fs_glob

import std.collection.*
import std.env.*
import std.fs.*
import std.sync.*

private let tempCounter = AtomicInt64(0)

/** Creates `dir` and its missing parents, and returns it. */
public func ensureDir(dir: Path): Path {
    if (!exists(dir)) {
        try {
            Directory.create(dir, recursive: true)
        } catch (e: FSException) {
            // Another process may have created it in the meantime.
            if (!exists(dir)) {
                throw e
            }
        }
    }
    if (!FileInfo(canonicalize(dir)).isDirectory()) {
        throw FSException("`${dir}` exists and is not a directory")
    }
    dir
}

public func ensureDir(dir: String): Path {
    ensureDir(Path(dir))
}

/**
 * Writes `content` to a temporary sibling and renames it over `path`, so readers
 * see either the old or the new file. Missing parent directories are created.
 */
public func atomicWrite(path: Path, content: Array<Byte>): Unit {
    let parent = ensureDir(parentOf(path))
    let temp = parent.join(".${path.fileName}.${getProcessId()}.${tempCounter.fetchAdd(1)}.tmp")
    try {
        File.writeTo(temp, content)
        rename(temp, to: path, overwrite: true)
    } catch (e: Exception) {
        removeIfExists(temp)
        throw e
    }
}

public func atomicWrite(path: Path, content: String): Unit {
    atomicWrite(path, content.toArray())
}

/** Like `atomicWrite`, but keeps the file and its timestamp when the content is identical. */
public func writeIfChanged(path: Path, content: Array<Byte>): Bool {
    if (isRegularFile(path) && File.readFrom(path) == content) {
        return false
    }
    atomicWrite(path, content)
    true
}

public func writeIfChanged(path: Path, content: String): Bool {
    writeIfChanged(path, content.toArray())
}

/** Copies `source` to `to` unless both have the same content; returns whether it copied. */
public func copyIfChanged(source: Path, to!: Path): Bool {
    if (!isRegularFile(source)) {
        throw FSException("`${source}` is not a file")
    }
    let real = canonicalize(source)
    let changed = writeIfChanged(to, File.readFrom(real))
    let executable = FileInfo(real).canExecute()
    if (FileInfo(to).canExecute() != executable) {
        FileInfo(to).setExecutable(executable)
    }
    changed
}

/**
 * Copies every file under `root` matching `pattern` into `to`, keeping relative
 * paths, and returns the destination paths. Unchanged files are left alone.
 * Missing paths do not match. Other traversal errors are reported before copying.
 */
public func stageFiles(root: Path, pattern: String, to!: Path): Array<Path> {
    let staged = ArrayList<Path>()
    for (relative in globRelative(root, pattern, strict: true)) {
        let destination = to.join(relative)
        copyIfChanged(root.join(relative), to: destination)
        staged.add(destination)
    }
    staged.toArray()
}

private func parentOf(path: Path): Path {
    let parent = path.parent
    if (parent.isEmpty()) {
        Path(".")
    } else {
        parent
    }
}

private func isRegularFile(path: Path): Bool {
    exists(path) && FileInfo(canonicalize(path)).isRegular()
}
