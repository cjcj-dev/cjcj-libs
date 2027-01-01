package vcpkg

import build_env.*
import std.fs.*
import target_lexicon.*

public class VcpkgException <: Exception {
    public init(message: String) {
        super(message)
    }

    protected override func getClassName(): String {
        "VcpkgException"
    }
}

public struct Library {
    public let triplet: String
    public let includeDir: Path
    public let linkFile: Path

    init(triplet: String, includeDir: Path, linkFile: Path) {
        this.triplet = triplet
        this.includeDir = includeDir
        this.linkFile = linkFile
    }
}

/** Resolve a linker name (e.g. z, not the port name zlib) in a single installed tree. */
public class Config {
    private let env: BuildEnv
    private let directives: Directives
    private var selected: ?String = None
    private var useDebug = false

    public init() {
        this(BuildEnv.current)
    }

    public init(env: BuildEnv, directives!: Directives = Directives.stdout) {
        this.env = env
        this.directives = directives
    }

    public func triplet(name: String): Config {
        selected = name
        this
    }

    public func debug(enabled: Bool): Config {
        useDebug = enabled
        this
    }

    public func findLibrary(name: String): Library {
        checkComponent(name)
        let root = env.require("VCPKG_ROOT")
        if (root.isEmpty()) {
            throw VcpkgException("VCPKG_ROOT must not be empty")
        }
        let triple = selected ?? env.get("VCPKG_TARGET_TRIPLET") ??
            defaultTriplet(env.get("CJPM_TARGET") ?? env.target())
        checkComponent(triple)
        let prefix = Path(root).join("installed").join(triple)
        let dir = prefix.join(if (useDebug) { "debug/lib" } else { "lib" })
        for ((file, kind) in candidates(triple, name)) {
            let path = dir.join(file)
            if (exists(path) && FileInfo(canonicalize(path)).isRegular()) {
                directives.linkSearch(dir, kind: SearchKind.Native)
                directives.linkLib(name, kind: kind)
                return Library(triple, prefix.join("include"), path)
            }
        }
        throw VcpkgException("library `${name}` not found in `${dir}`")
    }
}

private func candidates(triplet: String, name: String): Array<(String, ?LinkKind)> {
    if (triplet.contains("-windows")) {
        // A .lib can be either a static archive or an import library.
        return [("${name}.lib", None)]
    }
    let shared = if (triplet.contains("-mingw")) {
        "lib${name}.dll.a"
    } else if (triplet.contains("-osx") || triplet.contains("-ios")) {
        "lib${name}.dylib"
    } else {
        "lib${name}.so"
    }
    [(shared, Some(LinkKind.Dylib)), ("lib${name}.a", Some(LinkKind.Static))]
}

private func checkComponent(text: String): Unit {
    if (text.isEmpty() || text == "." || text == ".." || text.startsWith("-")) {
        throw VcpkgException("expected a library name or triplet, got `${text}`")
    }
    for (c in text.toRuneArray()) {
        if (!(c.isAsciiLetter() || c.isAsciiNumber() || [r'-', r'_', r'.', r'+'].contains(c))) {
            throw VcpkgException("invalid character in library name or triplet `${text}`")
        }
    }
}

private func defaultTriplet(target: String): String {
    let triple = Triple.parse(target) ?? throw VcpkgException("unknown target `${target}`; set triplet explicitly")
    let arch = match (triple.arch) {
        case X86_64 => "x64"
        case X86 => "x86"
        case Aarch64 | Arm64 => "arm64"
        case Arm => "arm"
        case Riscv64 => "riscv64"
        case _ => throw VcpkgException("unsupported architecture in `${target}`; set triplet explicitly")
    }
    let platform = match (triple.os) {
        case Linux => match (triple.environment) {
            case Android => "android"
            case Ohos => "ohos"
            case _ => "linux"
        }
        case Darwin => "osx"
        case Ios => "ios"
        case Windows => match (triple.environment) {
            case Mingw | Gnu => "mingw-dynamic"
            case _ => "windows"
        }
        case _ => throw VcpkgException("unsupported platform in `${target}`; set triplet explicitly")
    }
    "${arch}-${platform}"
}
