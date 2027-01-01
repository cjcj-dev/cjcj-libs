package vcpkg

import build_env.*
import std.collection.ArrayList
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
    /** DLL directory of the tree; it exists only for Windows triplets with shared libraries. */
    public let binDir: Path
    /** `None` for a `.lib` that may be either a static archive or an import library. */
    public let kind: ?LinkKind

    init(triplet: String, includeDir: Path, linkFile: Path, binDir: Path, kind: ?LinkKind) {
        this.triplet = triplet
        this.includeDir = includeDir
        this.linkFile = linkFile
        this.binDir = binDir
        this.kind = kind
    }
}

/** Resolve a linker name (e.g. z, not the port name zlib) in a single installed tree. */
public class Config {
    private let env: BuildEnv
    private let directives: Directives
    private var selected: ?String = None
    private var useDebug = false
    private var shared: ?Bool = None
    private var installed: ?Path = None
    private var printLink = true
    private var printEnv = false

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

    /** Prefer shared (`true`) or static (`false`) libraries; overrides `VCPKG_DYNAMIC`. */
    public func dynamic(enabled: Bool): Config {
        shared = enabled
        this
    }

    /** Tree that holds the triplets, such as `vcpkg_installed` of a manifest-mode project. */
    public func installedDir(dir: Path): Config {
        installed = dir
        this
    }

    public func installedDir(dir: String): Config {
        installedDir(Path(dir))
    }

    /** Whether to print link directives; on by default. */
    public func cjpmMetadata(enabled: Bool): Config {
        printLink = enabled
        this
    }

    /** Same as `cjpmMetadata`. */
    public func emitMetadata(enabled: Bool): Config {
        cjpmMetadata(enabled)
    }

    /**
     * Whether to print `rerun-if-env-changed` for the vcpkg variables. Off by default, because
     * any rerun directive turns off cjpm's package-wide change detection.
     */
    public func envMetadata(enabled: Bool): Config {
        printEnv = enabled
        this
    }

    public func findLibrary(name: String): Library {
        checkComponent(name)
        if (printEnv) {
            for (variable in ["VCPKG_ROOT", "VCPKG_TARGET_TRIPLET", "VCPKG_DEFAULT_TRIPLET", "VCPKG_DYNAMIC"]) {
                directives.rerunIfEnvChanged(variable)
            }
        }
        let tree = installedTree()
        let preference: ?Bool = match (shared) {
            case Some(_) => shared
            case None => dynamicFromEnv()
        }
        let searched = ArrayList<String>()
        for (triplet in triplets(preference)) {
            checkComponent(triplet)
            let prefix = tree.join(triplet)
            let (dir, binDir) = if (useDebug) {
                (prefix.join("debug/lib"), prefix.join("debug/bin"))
            } else {
                (prefix.join("lib"), prefix.join("bin"))
            }
            for ((file, kind) in candidates(triplet, name, preference ?? true)) {
                let path = dir.join(file)
                if (exists(path) && FileInfo(canonicalize(path)).isRegular()) {
                    if (printLink) {
                        directives.linkSearch(dir, kind: SearchKind.Native)
                        directives.linkLib(name, kind: kind)
                    }
                    return Library(triplet, prefix.join("include"), path, binDir, kind)
                }
            }
            searched.add("`${dir}`")
        }
        throw VcpkgException("library `${name}` not found in ${String.join(searched.toArray(), delimiter: ", ")}")
    }

    private func installedTree(): Path {
        if (let Some(dir) <- installed) {
            return match (env.get("CJPM_MANIFEST_DIR")) {
                case Some(base) where !dir.isAbsolute() => Path(base).join(dir)
                case _ => dir
            }
        }
        let root = env.require("VCPKG_ROOT")
        if (root.isEmpty()) {
            throw VcpkgException("VCPKG_ROOT must not be empty")
        }
        Path(root).join("installed")
    }

    private func dynamicFromEnv(): ?Bool {
        match (env.get("VCPKG_DYNAMIC")?.toAsciiLower()) {
            case Some("1") | Some("true") | Some("on") | Some("yes") => true
            case Some("0") | Some("false") | Some("off") | Some("no") => false
            case Some("") | None => None
            case Some(other) => throw VcpkgException("`VCPKG_DYNAMIC` must be a boolean, got `${other}`")
        }
    }

    /** Triplets to search: exactly one when it was chosen explicitly, otherwise the target's variants. */
    private func triplets(preference: ?Bool): Array<String> {
        if (let Some(name) <- selected) {
            return [name]
        }
        if (let Some(name) <- nonEmpty("VCPKG_TARGET_TRIPLET")) {
            return [name]
        }
        let target = TargetInfo(env.effectiveTarget())
        if ((target.arch == "x86_64" || target.arch == "aarch64") && target.pointerWidth == 32) {
            throw VcpkgException("no default triplet for `${target.triple}`; set VCPKG_TARGET_TRIPLET explicitly")
        }
        let fallback = nonEmpty("VCPKG_DEFAULT_TRIPLET")
        let host = TargetInfo(env.get("HOST") ?? target.triple)
        if (let Some(name) <- fallback && target.isEquivalent(host)) {
            return [name]
        }
        let base = baseTriplet(target.triple)
        // A shared arch/OS prefix cannot distinguish a host default for another ABI.
        if (let Some(name) <- fallback && (host.arch != target.arch || host.os != target.os) &&
            (name == base || name.startsWith(base + "-"))) {
            return [name]
        }
        tripletVariants(base, preference)
    }

    private func nonEmpty(name: String): ?String {
        match (env.get(name)) {
            case Some(v) where !v.isEmpty() => v
            case _ => None
        }
    }
}

/** Triplets shipped with vcpkg for `base`, in the order in which they are preferred. */
private func tripletVariants(base: String, preference: ?Bool): Array<String> {
    if (base.endsWith("-mingw")) {
        return match (preference) {
            case Some(true) => ["${base}-dynamic"]
            case Some(false) => ["${base}-static"]
            case None => ["${base}-dynamic", "${base}-static"]
        }
    }
    if (base.endsWith("-windows")) {
        return match (preference) {
            case Some(true) => [base]
            case Some(false) => ["${base}-static", "${base}-static-md"]
            case None => [base, "${base}-static", "${base}-static-md"]
        }
    }
    if (base.endsWith("-linux") || base.endsWith("-osx")) {
        return match (preference) {
            case Some(true) => ["${base}-dynamic", base]
            case _ => [base, "${base}-dynamic"]
        }
    }
    [base]
}

private func candidates(triplet: String, name: String, preferShared: Bool): Array<(String, ?LinkKind)> {
    if (triplet.contains("-windows")) {
        // Outside the static triplets a .lib can be a static archive or an import library.
        return [("${name}.lib", if (triplet.contains("-static")) { Some(LinkKind.Static) } else { None })]
    }
    let sharedFile = if (triplet.contains("-mingw")) {
        "lib${name}.dll.a"
    } else if (triplet.contains("-osx") || triplet.contains("-ios")) {
        "lib${name}.dylib"
    } else {
        "lib${name}.so"
    }
    let sharedEntry: (String, ?LinkKind) = (sharedFile, Some(LinkKind.Dylib))
    let staticEntry: (String, ?LinkKind) = ("lib${name}.a", Some(LinkKind.Static))
    if (preferShared) {
        [sharedEntry, staticEntry]
    } else {
        [staticEntry, sharedEntry]
    }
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

/** Architecture and platform part of the triplet, without a linkage suffix. */
private func baseTriplet(target: String): String {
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
            case Mingw | Gnu => "mingw"
            case _ => "windows"
        }
        case _ => throw VcpkgException("unsupported platform in `${target}`; set triplet explicitly")
    }
    "${arch}-${platform}"
}
