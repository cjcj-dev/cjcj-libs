package pkg_config

import std.collection.*
import std.fs.*

/** Why a probe did not produce a library. */
public enum ProbeFailure {
    /** Turned off by the named variable, such as `ZLIB_NO_PKG_CONFIG`. */
    | Disabled(String)
    /** Cross compiling without `PKG_CONFIG_ALLOW_CROSS` or a target-specific pkg-config. */
    | CrossCompilation
    /** The pkg-config program was not found. */
    | NotInstalled
    /** pkg-config does not know the package, or its version does not match. */
    | NotFound
}

public class PkgConfigException <: Exception {
    public let reason: ProbeFailure

    public init(reason: ProbeFailure, message: String) {
        super(message)
        this.reason = reason
    }

    protected override func getClassName(): String {
        "PkgConfigException"
    }
}

/** Everything pkg-config reported about one package. */
public class Library {
    /** Names from `-l`. */
    public let libs: Array<String>
    /** Directories from `-L`. */
    public let linkPaths: Array<Path>
    /** Names from `-framework`. */
    public let frameworks: Array<String>
    /** Directories from `-F`. */
    public let frameworkPaths: Array<Path>
    /** Directories from `-I`, `-isystem`, `-iquote` and `-idirafter`. */
    public let includePaths: Array<Path>
    /** Macros from `-D`; the value is `None` for a plain `-DNAME`. */
    public let defines: Map<String, ?String>
    /** Remaining `-Wl,` options and `-Xlinker` argument pairs, in order. */
    public let linkArgs: Array<String>
    /** Libraries given by path, such as `/opt/lib/libfoo.a`. */
    public let linkFiles: Array<Path>
    /** Every compiler option, in the order reported, ready to pass to a C compiler. */
    public let cflags: Array<String>
    public let version: String

    init(flags: ParsedFlags, version: String) {
        this.libs = flags.libs.toArray()
        this.linkPaths = flags.linkPaths.toArray()
        this.frameworks = flags.frameworks.toArray()
        this.frameworkPaths = flags.frameworkPaths.toArray()
        this.includePaths = flags.includePaths.toArray()
        this.defines = flags.defines
        this.linkArgs = flags.linkArgs.toArray()
        this.linkFiles = flags.linkFiles.toArray()
        this.cflags = flags.cflags.toArray()
        this.version = version
    }
}

enum LinkInput {
    | NamedLib(String)
    | FrameworkLib(String)
    | LibraryFile(Path)
    | RawArg(String)
}

class ParsedFlags {
    let inputs = ArrayList<LinkInput>()
    let libs = ArrayList<String>()
    let linkPaths = ArrayList<Path>()
    let frameworks = ArrayList<String>()
    let frameworkPaths = ArrayList<Path>()
    let includePaths = ArrayList<Path>()
    let defines = HashMap<String, ?String>()
    let linkArgs = ArrayList<String>()
    let linkFiles = ArrayList<Path>()
    let cflags = ArrayList<String>()

    init(output: String) {
        let words = splitFlags(output)
        var i = 0
        while (i < words.size) {
            let word = words[i]
            i++
            if (word == "-Xlinker") {
                addInput(RawArg(word))
                if (i < words.size) {
                    addInput(RawArg(words[i]))
                    i++
                }
            } else if (["-framework", "-isystem", "-iquote", "-idirafter"].contains(word)) {
                if (i < words.size) {
                    if (word == "-framework") {
                        addInput(FrameworkLib(words[i]))
                    } else {
                        addUnique(includePaths, Path(words[i]))
                        cflags.add(word)
                        cflags.add(words[i])
                    }
                    i++
                }
            } else if (word.startsWith("-Wl,")) {
                parseLinkerOption(word)
            } else if (["-I", "-L", "-F", "-D", "-l"].contains(word)) {
                if (i < words.size) {
                    parseShortOption(word + words[i])
                    i++
                }
            } else if (word.size > 2) {
                parseShortOption(word)
            }
        }
    }

    // Keep the lookup fields in sync without losing interleaving or repetitions.
    private func addInput(input: LinkInput): Unit {
        inputs.add(input)
        match (input) {
            case NamedLib(name) => libs.add(name)
            case FrameworkLib(name) => frameworks.add(name)
            case LibraryFile(path) => linkFiles.add(path)
            case RawArg(arg) => linkArgs.add(arg)
        }
    }

    private func parseShortOption(word: String): Unit {
        let value = word[2..]
        let linkOnly = word.startsWith("-L") || word.startsWith("-l") || word == "-rdynamic" || word == "-static"
        if (word.startsWith("-") && !linkOnly) {
            addUnique(cflags, word)
        }
        match (word[0..2]) {
            case "-L" => addUnique(linkPaths, Path(value))
            case "-F" => addUnique(frameworkPaths, Path(value))
            case "-I" => addUnique(includePaths, Path(value))
            case "-l" => addInput(NamedLib(value))
            case "-D" =>
                match (value.indexOf("=")) {
                    case Some(at) => defines[value[0..at]] = Some(value[at + 1..])
                    case None => defines[value] = None
                }
            case _ =>
                let path = Path(word)
                if (path.isAbsolute() && isLibraryFile(path.fileName)) {
                    addInput(LibraryFile(path))
                }
        }
    }

    private func parseLinkerOption(word: String): Unit {
        let parts = word.split(",", removeEmpty: true)
        if (parts.size == 3 && parts[1] == "-framework") {
            addInput(FrameworkLib(parts[2]))
        } else if (parts.size > 1) {
            addInput(RawArg(word))
        }
    }
}

private func isLibraryFile(name: String): Bool {
    for (suffix in [".a", ".so", ".dylib", ".tbd", ".lib"]) {
        if (name.endsWith(suffix)) {
            return true
        }
    }
    name.contains(".so.")
}

private func addUnique<T>(list: ArrayList<T>, item: T): Unit where T <: Equatable<T> {
    if (!list.contains(item)) {
        list.add(item)
    }
}

/** Splits pkg-config output into words, honouring backslash escapes and quotes. */
func splitFlags(output: String): Array<String> {
    let words = ArrayList<String>()
    let word = ArrayList<Byte>()
    var started = false
    var openQuote: Byte = 0
    let bytes = output.toArray()
    var i = 0
    while (i < bytes.size) {
        let c = bytes[i]
        if (c == b'\\' && openQuote != b'\'' && i + 1 < bytes.size) {
            i++
            word.add(bytes[i])
            started = true
        } else if (openQuote != 0) {
            if (c == openQuote) {
                openQuote = 0
            } else {
                word.add(c)
            }
        } else if (c == b'"' || c == b'\'') {
            openQuote = c
            started = true
        } else if (c == b' ' || c == b'\t' || c == b'\n' || c == b'\r') {
            if (started) {
                words.add(String.fromUtf8(word.toArray()))
                word.clear()
                started = false
            }
        } else {
            word.add(c)
            started = true
        }
        i++
    }
    if (started) {
        words.add(String.fromUtf8(word.toArray()))
    }
    words.toArray()
}
