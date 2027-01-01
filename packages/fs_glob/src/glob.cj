package fs_glob

import std.collection.*
import std.fs.*
import std.sort.*

/** The glob pattern is not well formed. */
public class GlobException <: Exception {
    public init(message: String) {
        super(message)
    }

    protected override func getClassName(): String {
        "GlobException"
    }
}

/**
 * Returns the files under `root` whose path relative to `root` matches `pattern`,
 * sorted by path.
 *
 * Supported syntax: `*` and `?` within one component, `**` as a whole component
 * for any number of directories, `[a-z]` / `[!a-z]`, and `{a,b}` alternatives.
 * Patterns always use `/`. Symbolic links to directories are not followed.
 */
public func glob(root: Path, pattern: String): Array<Path> {
    globRelative(root, pattern) |> map {relative: String => root.join(relative)} |> collectArray
}

public func glob(root: String, pattern: String): Array<Path> {
    glob(Path(root), pattern)
}

/** Tells whether a `/`-separated relative path matches `pattern`. */
public func globMatches(pattern: String, path: String): Bool {
    let components = path.split("/", removeEmpty: true)
    for (alternative in expandBraces(pattern)) {
        if (matchComponents(splitPattern(alternative), 0, components, 0)) {
            return true
        }
    }
    false
}

func globRelative(root: Path, pattern: String): Array<String> {
    let alternatives = expandBraces(pattern) |> map {p: String => splitPattern(p)} |> collectArray
    let found = ArrayList<String>()
    if (exists(root)) {
        walk(root, Array<String>(), alternatives, found)
    }
    let result = found.toArray()
    sort(result)
    result
}

private func walk(dir: Path, prefix: Array<String>, patterns: Array<Array<String>>, found: ArrayList<String>): Unit {
    for (entry in Directory.readFrom(dir)) {
        let name = entry.name
        let components = Array<String>(prefix.size + 1, {i: Int64 => if (i < prefix.size) { prefix[i] } else { name }})
        if (entry.isDirectory() && !entry.isSymbolicLink()) {
            if (patterns |> any {p: Array<String> => canDescend(p, components)}) {
                walk(dir.join(name), components, patterns, found)
            }
        } else if (patterns |> any {p: Array<String> => matchComponents(p, 0, components, 0)}) {
            if (!linksToNonFile(entry)) {
                found.add(String.join(components, delimiter: "/"))
            }
        }
    }
}

/** True for links to directories and for dangling links. */
private func linksToNonFile(entry: FileInfo): Bool {
    if (!entry.isSymbolicLink()) {
        return false
    }
    try {
        FileInfo(canonicalize(entry.path)).isDirectory()
    } catch (_: Exception) {
        true
    }
}

// Prunes directories that cannot contain a match, so that a pattern rooted in `src` never scans `target`.
private func canDescend(pattern: Array<String>, dir: Array<String>): Bool {
    for (i in 0..dir.size) {
        if (i >= pattern.size) {
            return false
        }
        if (pattern[i] == "**") {
            return true
        }
        if (!matchComponent(pattern[i].toArray(), 0, dir[i].toArray(), 0)) {
            return false
        }
    }
    pattern.size > dir.size
}

private func splitPattern(pattern: String): Array<String> {
    if (pattern.startsWith("/")) {
        throw GlobException("pattern `${pattern}` must be relative to the root directory")
    }
    let parts = pattern.split("/", removeEmpty: true) |> filter {p: String => p != "."} |> collectArray
    if (parts.isEmpty()) {
        throw GlobException("empty glob pattern")
    }
    for (part in parts) {
        if (part == "..") {
            throw GlobException("pattern `${pattern}` must not contain `..`")
        }
        if (part.contains("**") && part != "**") {
            throw GlobException("`**` must be a whole path component in `${pattern}`")
        }
        checkClasses(part, pattern)
    }
    parts
}

private func checkClasses(part: String, pattern: String): Unit {
    let bytes = part.toArray()
    var i = 0
    while (i < bytes.size) {
        if (bytes[i] == b'[') {
            i = classEnd(bytes, i) ?? throw GlobException("unclosed `[` in `${pattern}`")
        }
        i++
    }
}

private func matchComponents(pattern: Array<String>, pi: Int64, path: Array<String>, si: Int64): Bool {
    if (pi == pattern.size) {
        return si == path.size
    }
    if (pattern[pi] == "**") {
        for (next in si..=path.size) {
            if (matchComponents(pattern, pi + 1, path, next)) {
                return true
            }
        }
        return false
    }
    si < path.size && matchComponent(pattern[pi].toArray(), 0, path[si].toArray(), 0) &&
        matchComponents(pattern, pi + 1, path, si + 1)
}

private func matchComponent(p: Array<Byte>, pStart: Int64, s: Array<Byte>, sStart: Int64): Bool {
    var pi = pStart
    var si = sStart
    while (pi < p.size) {
        let c = p[pi]
        if (c == b'*') {
            for (next in si..=s.size) {
                if (matchComponent(p, pi + 1, s, next)) {
                    return true
                }
            }
            return false
        }
        if (si >= s.size) {
            return false
        }
        if (c == b'?') {
            si = nextChar(s, si)
            pi++
        } else if (c == b'[') {
            let end = classEnd(p, pi) ?? p.size
            if (!classMatches(p, pi + 1, end, s[si])) {
                return false
            }
            si = nextChar(s, si)
            pi = end + 1
        } else if (s[si] == c) {
            si++
            pi++
        } else {
            return false
        }
    }
    si == s.size
}

/** Advances over one UTF-8 encoded character. */
private func nextChar(s: Array<Byte>, at: Int64): Int64 {
    var i = at + 1
    while (i < s.size && (s[i] & 0xC0) == 0x80) {
        i++
    }
    i
}

private func classEnd(p: Array<Byte>, open: Int64): ?Int64 {
    var i = open + 1
    if (i < p.size && p[i] == b'!') {
        i++
    }
    i++ // A `]` in first position is a literal member.
    while (i < p.size) {
        if (p[i] == b']') {
            return i
        }
        i++
    }
    None
}

private func classMatches(p: Array<Byte>, start: Int64, end: Int64, c: Byte): Bool {
    var i = start
    let negated = p[i] == b'!'
    if (negated) {
        i++
    }
    var hit = false
    while (i < end) {
        if (i + 2 < end && p[i + 1] == b'-') {
            hit = hit || (p[i] <= c && c <= p[i + 2])
            i += 3
        } else {
            hit = hit || p[i] == c
            i++
        }
    }
    hit != negated
}

private func expandBraces(pattern: String): Array<String> {
    let bytes = pattern.toArray()
    var open = -1
    var depth = 0
    let commas = ArrayList<Int64>()
    for (i in 0..bytes.size) {
        let c = bytes[i]
        if (c == b'{') {
            if (depth == 0) {
                open = i
            }
            depth++
        } else if (c == b',' && depth == 1) {
            commas.add(i)
        } else if (c == b'}') {
            if (depth == 0) {
                throw GlobException("unmatched `}` in `${pattern}`")
            }
            depth--
            if (depth == 0) {
                return expandGroup(pattern, open, commas, i)
            }
        }
    }
    if (depth != 0) {
        throw GlobException("unclosed `{` in `${pattern}`")
    }
    [pattern]
}

private func expandGroup(pattern: String, open: Int64, commas: ArrayList<Int64>, close: Int64): Array<String> {
    let result = ArrayList<String>()
    var start = open + 1
    commas.add(close)
    for (end in commas) {
        result.add(all: expandBraces(pattern[0..open] + pattern[start..end] + pattern[close + 1..]))
        start = end + 1
    }
    result.toArray()
}
