package bindgen_lite

import std.collection.{ArrayList, HashMap}
import std.env.getVariable
import std.fs.{File, FileInfo, Path, exists, rename, removeIfExists}

private class Generator {
    let types: Types
    let output = StringBuilder()
    let declarations = HashMap<String, String>()

    init(packageName: String, target: String) {
        types = Types(target)
        let names = ArrayList<String>()
        for (part in packageName.split(".")) {
            if (!identifier(part)) {
                throw IllegalArgumentException("Invalid package name")
            }
            names.add(cjName(part))
        }
        if (names.isEmpty()) {
            throw IllegalArgumentException("Missing package name")
        }
        output.append("package " + String.join(names.toArray(), delimiter: ".") + "\n\n")
    }

    func emit(name: String, line: String): Unit {
        if (let Some(previous) <- declarations.get(name)) {
            if (previous != line) {
                throw IllegalArgumentException("Conflicting declarations for ${name}")
            }
            return
        }
        declarations[name] = line
        output.append(line)
        output.append("\n")
    }

    func alias(name: String, kind: String): Unit {
        let escaped = cjName(name)
        emit(name, "public type ${escaped} = ${kind}")
        types.aliases[name] = escaped
    }

    func enumeration(tokens: Array<String>, typedef: Bool): Unit {
        let brace = if (tokens[1] == "{") {
            1
        } else {
            2
        }
        if (brace >= tokens.size || tokens[brace] != "{") {
            return
        }
        let close = tokens.size - (if (typedef) {
            2
        } else {
            1
        })
        if (close <= brace || tokens[close] != "}") {
            throw IllegalArgumentException("Malformed enum")
        }
        var kind = "Int32"
        if (typedef) {
            let name = tokens[close + 1]
            if (!identifier(name)) {
                throw IllegalArgumentException("Invalid enum alias")
            }
            alias(name, kind)
            kind = cjName(name)
        }
        if (brace == 2) {
            types.aliases["enum " + tokens[1]] = kind
        }
        for ((name, line) in enumerators(tokens[brace + 1..close])) {
            emit(name, line)
        }
    }

    func statement(raw: Array<String>): Unit {
        if (raw.size < 2) {
            return
        }
        let typedef = raw[0] == "typedef"
        var start = if (typedef || raw[0] == "extern") {
            1
        } else {
            0
        }
        if (raw[start] == "\"C\"") {
            start++
        }
        let tokens = raw[start..]
        if (tokens.size < 2) {
            return
        }
        if (tokens[0] == "enum" && (tokens[1] == "{" || (tokens.size >= 3 && tokens[2] == "{"))) {
            enumeration(tokens, typedef)
        } else if (typedef) {
            let last = tokens.size - 1
            if (identifier(tokens[last])) {
                if (let Some(kind) <- types.resolve(tokens[..last])) {
                    alias(tokens[last], kind)
                }
            }
        } else if (let Some((name, line)) <- types.prototype(tokens)) {
            emit(name, line)
        }
    }

    func run(header: String): String {
        let tokens = tokenize(header)
        let current = ArrayList<String>()
        var i = 0
        var braces = 0
        var linkage = false
        while (i < tokens.size) {
            let token = tokens[i]
            i++
            if (token == "\n") {
                continue
            }
            if (token == "#") {
                let start = i
                while (i < tokens.size && tokens[i] != "\n") {
                    i++
                }
                if (let Some((name, line)) <- define(tokens[start..i])) {
                    emit(name, line)
                }
                continue
            }
            if (token == "{") {
                if (current.size == 2 && current[0] == "extern" && current[1] == "\"C\"") {
                    linkage = true
                    current.clear()
                    continue
                }
                braces++
            } else if (token == "}") {
                if (braces == 0 && linkage) {
                    linkage = false
                    continue
                }
                if (braces == 0) {
                    throw IllegalArgumentException("Unexpected '}'")
                }
                braces--
                // Ignore inline function definitions, including body semicolons.
                if (braces == 0 && current.size > 0 && current[0] != "typedef" && current[0] != "enum") {
                    current.clear()
                    continue
                }
            } else if (token == ";" && braces == 0) {
                statement(current.toArray())
                current.clear()
                continue
            }
            current.add(token)
        }
        if (braces != 0 || linkage) {
            throw IllegalArgumentException("Unclosed C block")
        }
        return output.toString()
    }
}

@When[os == "Windows"]
private let hostTarget = "host-windows"
@When[os != "Windows"]
private let hostTarget = ""

/** Translate a single header. TARGET controls the width of C long on Windows. */
public func generate(header: String, packageName!: String = "bindings",
    target!: String = getVariable("TARGET") ?? hostTarget): String {
    Generator(packageName, target).run(header)
}

/** Write a single source file in OUT_DIR and report the header to cjpm. */
public func generateFile(header: String, packageName!: String = "bindings", fileName!: String = "bindings.cj",
    target!: String = getVariable("TARGET") ?? hostTarget, outDir!: String = getVariable("OUT_DIR") ?? ""): Path {
    if (header.isEmpty() || header.contains("\n") || header.contains("\r") || header.contains("\0")) {
        throw IllegalArgumentException("Invalid header path")
    }
    if (outDir.isEmpty()) {
        throw IllegalArgumentException("OUT_DIR is required")
    }
    if (!fileName.endsWith(".cj") || !identifier(fileName[..fileName.size - 3])) {
        throw IllegalArgumentException("Expected a single .cj filename")
    }
    let input = if (Path(header).isAbsolute()) {
        Path(header)
    } else {
        Path(getVariable("CJPM_MANIFEST_DIR") ?? ".").join(header)
    }
    let path = Path(outDir).join(fileName)
    if (exists(path)) {
        let info = FileInfo(path)
        if (!info.isRegular() || info.isSymbolicLink()) {
            throw IllegalArgumentException("Expected a regular file at the output path")
        }
    }
    let source = generate(String.fromUtf8(File.readFrom(input)), packageName: packageName, target: target)
    // Finish the write before replacing a previous successful generation.
    let temp = File.createTemp(outDir)
    let staged = temp.info.path
    try {
        try {
            temp.write(source.toArray())
        } finally {
            temp.close()
        }
        rename(staged, to: path, overwrite: true)
    } finally {
        removeIfExists(staged)
    }
    println("cjpm::rerun-if-changed=${header}")
    return path
}
