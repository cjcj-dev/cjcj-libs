package pkg_config

import build_env.*
import std.collection.*
import std.fs.*

/**
 * Finds system libraries with pkg-config and tells cjpm how to link them.
 *
 * ```
 * let zlib = Config().atleastVersion("1.2").probe("zlib")
 * ```
 *
 * `PKG_CONFIG`, `PKG_CONFIG_PATH`, `PKG_CONFIG_LIBDIR` and `PKG_CONFIG_SYSROOT_DIR`
 * can be given per target, for example `PKG_CONFIG_PATH_aarch64_linux_gnu`.
 */
public class Config {
    private let context: BuildEnv
    private let directives: Directives
    private let constraints = ArrayList<(String, String)>()
    private let extraArgs = ArrayList<String>()
    private var staticLink: ?Bool = None
    private var printMetadata = true
    private var emitEnvMetadata = true
    private var targetTriple: ?String = None
    private var hostTriple: ?String = None

    public init() {
        this(BuildEnv.current)
    }

    /** Uses `env` instead of the process environment, and writes directives to `directives`. */
    public init(env: BuildEnv, directives!: Directives = Directives.stdout) {
        context = env
        this.directives = directives
    }

    public func atleastVersion(version: String): Config {
        constrain([(">=", version)])
    }

    public func exactVersion(version: String): Config {
        constrain([("=", version)])
    }

    /** Accepts versions from `low` (inclusive) up to `high` (exclusive). */
    public func rangeVersion(low: String, high: String): Config {
        constrain([(">=", low), ("<", high)])
    }

    /**
     * Requests static linking. Without this call the variables `<NAME>_STATIC`,
     * `<NAME>_DYNAMIC`, `PKG_CONFIG_ALL_STATIC` and `PKG_CONFIG_ALL_DYNAMIC` decide.
     */
    public func statik(enabled: Bool): Config {
        staticLink = enabled
        this
    }

    /** Appends an argument to the pkg-config command line. */
    public func arg(argument: String): Config {
        extraArgs.add(argument)
        this
    }

    public func target(triple: String): Config {
        targetTriple = triple
        this
    }

    public func host(triple: String): Config {
        hostTriple = triple
        this
    }

    /** Whether to print link directives; on by default. */
    public func cjpmMetadata(enabled: Bool): Config {
        printMetadata = enabled
        this
    }

    /** Same as `cjpmMetadata`. */
    public func emitMetadata(enabled: Bool): Config {
        cjpmMetadata(enabled)
    }

    /** Same as `cjpmMetadata`, under the name used by the Rust crate. */
    public func cargoMetadata(enabled: Bool): Config {
        cjpmMetadata(enabled)
    }

    /** Whether to print `rerun-if-env-changed` for the variables read; on by default. */
    public func envMetadata(enabled: Bool): Config {
        emitEnvMetadata = enabled
        this
    }

    /** Looks up `name` and throws `PkgConfigException` when it is not usable. */
    public func probe(name: String): Library {
        let variables = TargetVariables(context, targetTriple ?? context.effectiveTarget(), hostTriple ?? context.host())
        try {
            probeWith(variables, name)
        } finally {
            if (emitEnvMetadata) {
                for (variable in variables.consulted) {
                    directives.rerunIfEnvChanged(variable)
                }
            }
        }
    }

    private func probeWith(variables: TargetVariables, name: String): Library {
        let prefix = envSegment(name)
        let disabledBy = "${prefix}_NO_PKG_CONFIG"
        if (variables.exact(disabledBy).isSome()) {
            throw PkgConfigException(Disabled(disabledBy), "pkg-config for `${name}` is disabled by `${disabledBy}`")
        }
        if (variables.isCross && !crossAllowed(variables)) {
            throw PkgConfigException(CrossCompilation,
                "pkg-config is not configured for `${variables.target.triple}`; set `PKG_CONFIG_SYSROOT_DIR` or " +
                "`PKG_CONFIG` for the target, or `PKG_CONFIG_ALLOW_CROSS=1` to use the host's packages")
        }
        let program = locate(variables)
        let isStatic = staticLink ?? staticFromEnv(variables, prefix)
        let childEnv = commandEnv(variables)

        let flags = ParsedFlags(run(program, childEnv, queryArgs(name, isStatic)))
        let version = run(program, childEnv, ["--modversion", name]).trimAscii()
        let library = Library(flags, version)
        if (printMetadata) {
            emitLink(flags, isStatic, variables)
        }
        library
    }

    func queryArgs(name: String, isStatic: Bool): Array<String> {
        let arguments = ArrayList<String>()
        if (isStatic) {
            arguments.add("--static")
        }
        arguments.add(all: ["--libs", "--cflags"])
        arguments.add(all: extraArgs)
        if (constraints.isEmpty()) {
            arguments.add(name)
        }
        for ((operation, version) in constraints) {
            arguments.add("${name} ${operation} ${version}")
        }
        arguments.toArray()
    }

    private func constrain(items: Array<(String, String)>): Config {
        constraints.clear()
        constraints.add(all: items)
        this
    }

    private func crossAllowed(variables: TargetVariables): Bool {
        match (variables.targeted("PKG_CONFIG_ALLOW_CROSS")) {
            case Some("0") => false
            case Some(_) => true
            case None =>
                variables.targeted("PKG_CONFIG").isSome() || variables.targeted("PKG_CONFIG_SYSROOT_DIR").isSome()
        }
    }

    private func staticFromEnv(variables: TargetVariables, prefix: String): Bool {
        if (variables.exact("${prefix}_STATIC").isSome()) {
            return true
        }
        if (variables.exact("${prefix}_DYNAMIC").isSome()) {
            return false
        }
        variables.exact("PKG_CONFIG_ALL_STATIC").isSome() && variables.exact("PKG_CONFIG_ALL_DYNAMIC").isNone()
    }

    private func locate(variables: TargetVariables): Path {
        let names = match (variables.targeted("PKG_CONFIG")) {
            case Some(configured) => [configured]
            case None => ["pkg-config", "pkgconf"]
        }
        for (name in names) {
            if (let Some(found) <- findExecutable(name, searchPath: context.get("PATH"))) {
                return found
            }
        }
        throw PkgConfigException(NotInstalled,
            "`${names[0]}` was not found; install pkg-config or set `PKG_CONFIG` to its path")
    }

    private func commandEnv(variables: TargetVariables): Map<String, String> {
        // System directories are reported too, so that callers see where a library lives.
        let result = HashMap<String, String>([
            ("PKG_CONFIG_ALLOW_SYSTEM_LIBS", "1"),
            ("PKG_CONFIG_ALLOW_SYSTEM_CFLAGS", "1")
        ])
        for (name in ["PKG_CONFIG_PATH", "PKG_CONFIG_LIBDIR", "PKG_CONFIG_SYSROOT_DIR"]) {
            if (let Some(v) <- variables.targeted(name)) {
                result[name] = v
            }
        }
        result
    }

    private func run(program: Path, childEnv: Map<String, String>, arguments: Array<String>): String {
        let output = runCommand(program.toString(), arguments, environment: childEnv)
        if (!output.success) {
            throw PkgConfigException(NotFound,
                "${describeCommand(program.toString(), arguments)} failed with exit code ${output.exitCode}:\n" +
                output.stderr)
        }
        output.stdout
    }

    private func emitLink(flags: ParsedFlags, isStatic: Bool, variables: TargetVariables): Unit {
        let systemRoot = Path(variables.targeted("PKG_CONFIG_SYSROOT_DIR") ?? "/usr")
        let paths = flags.linkPaths.toArray()
        for (dir in paths) {
            directives.linkSearch(dir, kind: SearchKind.Native)
        }
        for (dir in flags.frameworkPaths) {
            directives.linkSearch(dir, kind: SearchKind.FrameworkDir)
        }
        for (input in flags.inputs) {
            match (input) {
                case NamedLib(name) =>
                    if (isStatic && hasStaticArchive(name, paths, systemRoot)) {
                        directives.linkLib(name, kind: LinkKind.Static)
                    } else {
                        directives.linkLib(name)
                    }
                case FrameworkLib(name) => directives.linkLib(name, kind: LinkKind.Framework)
                case LibraryFile(file) => directives.linkArg(file.toString())
                case RawArg(argument) => directives.linkArg(argument)
            }
        }
    }
}

/** System directories do not count: linking libc and friends statically is rarely intended. */
func hasStaticArchive(name: String, dirs: Array<Path>, systemRoot: Path): Bool {
    let root = systemRoot.toString()
    for (dir in dirs) {
        let text = dir.toString()
        let isSystem = text == root || text.startsWith(if (root.endsWith("/")) { root } else { root + "/" })
        if (!isSystem && exists(dir.join("lib${name}.a"))) {
            return true
        }
    }
    false
}
