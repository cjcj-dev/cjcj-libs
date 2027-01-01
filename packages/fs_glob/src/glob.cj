package fs_glob

import build_env.Directives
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
 * for any number of directories, `[a-z]` / `[!a-z]` / `[^a-z]`, and `{a,b}` alternatives.
 * A backslash makes the next character literal. Patterns always use `/`. Symbolic links to
 * directories are not followed, and unreadable directories are skipped.
 */
public func glob(root: Path, pattern: String): Array<Path> {
    globRelative(root, pattern) |> map {relative: String => root.join(relative)} |> collectArray
}

public func glob(root: String, pattern: String): Array<Path> {
    glob(Path(root), pattern)
}

/**
 * Returns the files that match an absolute pattern, or one relative to the working directory.
 * Leading components without wildcards may contain `..` and symbolic links.
 */
public func glob(pattern: String): Array<Path> {
    let found = ArrayList<String>()
    for (alternative in expandBraces(pattern)) {
        let (base, rest) = splitLiteralPrefix(alternative)
        for (relative in globRelative(Path(if (base.isEmpty()) { "." } else { base }), rest)) {
            found.add(if (base.isEmpty() || base.endsWith("/")) { base + relative } else { "${base}/${relative}" })
        }
    }
    let sorted = found.toArray()
    sort(sorted)
    let result = ArrayList<Path>()
    for (i in 0..sorted.size where i == 0 || sorted[i] != sorted[i - 1]) {
        result.add(Path(sorted[i]))
    }
    result.toArray()
}

/** Like `globMatches`, but the pattern and the path may also both be absolute. */
public func matchPattern(pattern: String, path: String): Bool {
    let components = path.split("/", removeEmpty: true) |> filter {p: String => p != "."} |> collectArray
    for (alternative in expandBraces(pattern)) {
        let absolute = alternative.startsWith("/")
        let parts = splitPattern(if (absolute) { alternative.trimStart("/") } else { alternative })
        if (absolute == path.startsWith("/") && matchComponents(parts, 0, components, 0)) {
            return true
        }
    }
    false
}

public func matchPattern(pattern: String, path: Path): Bool {
    matchPattern(pattern, path.toString())
}

/**
 * Prints `rerun-if-changed` for every file that matches, and returns those files.
 * cjpm does not notice files added later; also pass it the directory if those matter.
 */
public func emitRerunIfChanged(root: Path, pattern: String,
    directives!: Directives = Directives.stdout): Array<Path> {
    emitRerunIfChanged(glob(root, pattern), directives: directives)
}

public func emitRerunIfChanged(pattern: String, directives!: Directives = Directives.stdout): Array<Path> {
    emitRerunIfChanged(glob(pattern), directives: directives)
}

public func emitRerunIfChanged(files: Array<Path>, directives!: Directives = Directives.stdout): Array<Path> {
    for (file in files) {
        directives.rerunIfChanged(file)
    }
    files
}

/** Splits off the leading components that contain no wildcard; the last one always stays in the pattern. */
private func splitLiteralPrefix(pattern: String): (String, String) {
    let parts = pattern.split("/", removeEmpty: true) |> filter {p: String => p != "."} |> collectArray
    var count = 0
    while (count + 1 < parts.size && !hasWildcard(parts[count])) {
        count++
    }
    var base = String.join(parts[0..count], delimiter: "/")
    if (pattern.startsWith("/")) {
        base = "/" + base
    } else if (base.endsWith(":")) {
        base += "/"
    }
    (base, String.join(parts[count..], delimiter: "/"))
}

private func hasWildcard(part: String): Bool {
    part.contains("*") || part.contains("?") || part.contains("[") || part.contains("\\")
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

func globRelative(root: Path, pattern: String, strict!: Bool = false): Array<String> {
    let alternatives = expandBraces(pattern) |> map {p: String => splitPattern(p)} |> collectArray
    let found = ArrayList<String>()
    walk(root, Array<String>(), alternatives, found, strict)
    let result = found.toArray()
    sort(result)
    result
}

private func walk(dir: Path, prefix: Array<String>, patterns: Array<Array<String>>, found: ArrayList<String>,
    strict: Bool): Unit {
    let entries = try {
        Directory.readFrom(dir)
    } catch (e: FSException) {
        if (strict && !confirmedMissing(dir)) {
            throw e
        }
        return
    }
    for (entry in entries) {
        let name = entry.name
        let components = Array<String>(prefix.size + 1, {i: Int64 => if (i < prefix.size) { prefix[i] } else { name }})
        try {
            let link = entry.isSymbolicLink()
            if (link || !entry.isDirectory()) {
                let matches = patterns |> any {p: Array<String> => matchComponents(p, 0, components, 0)}
                if (matches && (!link || !FileInfo(canonicalize(entry.path)).isDirectory())) {
                    found.add(String.join(components, delimiter: "/"))
                }
                continue
            }
        } catch (e: FSException) {
            if (strict && !confirmedMissing(entry.path)) {
                throw e
            }
            continue
        }
        if (patterns |> any {p: Array<String> => canDescend(p, components)}) {
            walk(dir.join(name), components, patterns, found, strict)
        }
    }
}

// FSException has no errno and exists() also returns false on access errors.
// On failure only, confirm absence by listing the nearest accessible parent.
private func confirmedMissing(path: Path): Bool {
    var current = path
    let links = HashSet<Path>()
    while (!current.isEmpty()) {
        let parent = current.parent
        let dir = if (parent.isEmpty()) { Path(".") } else { parent }
        let name = current.fileName
        if (exists(current)) {
            if (!FileInfo(current).isSymbolicLink() || !links.add(canonicalize(dir).join(name))) {
                return false
            }
            let target = SymbolicLink.readFrom(current)
            current = if (target.isAbsolute()) { target } else { dir.join(target) }
        } else if (exists(dir)) {
            let entries = Directory.readFrom(canonicalize(dir))
            return !(entries |> any {entry: FileInfo => entry.name == name})
        } else if (dir == current) {
            return false
        } else {
            current = dir
        }
    }
    false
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
        checkComponent(part, pattern)
    }
    parts
}

/** Rejects unclosed classes, a trailing escape and `**` next to other characters. */
private func checkComponent(part: String, pattern: String): Unit {
    let bytes = part.toArray()
    var i = 0
    while (i < bytes.size) {
        if (bytes[i] == b'\\') {
            i++
            if (i == bytes.size) {
                throw GlobException("nothing follows the last `\\` of a path component in `${pattern}`")
            }
        } else if (bytes[i] == b'[') {
            i = classEnd(bytes, i) ?? throw GlobException("unclosed `[` in `${pattern}`")
        } else if (bytes[i] == b'*' && i + 1 < bytes.size && bytes[i + 1] == b'*' && part != "**") {
            throw GlobException("`**` must be a whole path component in `${pattern}`")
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
            let (char, next) = charAt(s, si)
            if (!classMatches(p, pi + 1, end, char)) {
                return false
            }
            si = next
            pi = end + 1
        } else if (c == b'\\' && pi + 1 < p.size) {
            if (s[si] != p[pi + 1]) {
                return false
            }
            si++
            pi += 2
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

/** One character as its UTF-8 bytes, which order like code points, and the index after it. */
private func charAt(s: Array<Byte>, at: Int64): (UInt64, Int64) {
    let next = nextChar(s, at)
    var value: UInt64 = 0
    for (i in at..next) {
        value = (value << 8) | UInt64(s[i])
    }
    (value, next)
}

private func isNegation(c: Byte): Bool {
    c == b'!' || c == b'^'
}

private func classEnd(p: Array<Byte>, open: Int64): ?Int64 {
    var i = open + 1
    if (i < p.size && isNegation(p[i])) {
        i++
    }
    let first = i
    while (i < p.size) {
        if (p[i] == b'\\') {
            i++
        } else if (p[i] == b']' && i != first) { // A `]` in first position is a literal member.
            return i
        }
        i++
    }
    None
}

private func classMember(p: Array<Byte>, at: Int64, end: Int64): (UInt64, Int64) {
    charAt(p, if (p[at] == b'\\' && at + 1 < end) { at + 1 } else { at })
}

private func classMatches(p: Array<Byte>, start: Int64, end: Int64, c: UInt64): Bool {
    let negated = isNegation(p[start])
    var i = if (negated) { start + 1 } else { start }
    var hit = false
    while (i < end) {
        let (low, next) = classMember(p, i, end)
        i = next
        if (i + 1 < end && p[i] == b'-') {
            let (high, after) = classMember(p, i + 1, end)
            hit = hit || (low <= c && c <= high)
            i = after
        } else {
            hit = hit || low == c
        }
    }
    hit != negated
}

private func expandBraces(pattern: String): Array<String> {
    let bytes = pattern.toArray()
    var open = -1
    var depth = 0
    let commas = ArrayList<Int64>()
    var i = 0
    while (i < bytes.size) {
        let c = bytes[i]
        if (c == b'\\') {
            i++
        } else if (c == b'[') {
            i = classEnd(bytes, i) ?? i
        } else if (c == b'{') {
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
        i++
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
