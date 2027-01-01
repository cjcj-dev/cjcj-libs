package cc

import build_env.*
import fs_glob.*
import std.collection.*
import std.env.*
import std.fs.*
import std.io.*

/**
 * Compiles C, C++ and assembly sources into a static library.
 *
 * ```
 * Build().file("src/demo.c").include("include").compile("demo")
 * ```
 *
 * Settings that are not given come from the build-script environment: `TARGET`,
 * `HOST`, `OUT_DIR`, `OPT_LEVEL`, `DEBUG` and `NUM_JOBS`. Relative paths are
 * resolved against `CJPM_MANIFEST_DIR`.
 */
public class Build {
    private let context: BuildEnv
    private let directives: Directives
    private let sources = ArrayList<Path>()
    private let extraObjects = ArrayList<Path>()
    private let includeDirs = ArrayList<Path>()
    private let defines = ArrayList<(String, ?String)>()
    private let flags = ArrayList<String>()
    private let optionalFlags = ArrayList<String>()
    private let childEnv = HashMap<String, String>()
    private var isCpp = false
    private var standard: ?String = None
    private var cppRuntime: ?String = None
    private var optimization: ?String = None
    private var debugInfo: ?Bool = None
    private var positionIndependent: ?Bool = None
    private var wall: ?Bool = None
    private var wextra: ?Bool = None
    private var werror = false
    private var staticRuntime = false
    private var outputDir: ?Path = None
    private var targetTriple: ?String = None
    private var hostTriple: ?String = None
    private var compilerCommand: ?String = None
    private var archiverCommand: ?String = None
    private var printMetadata = true

    public init() {
        this(BuildEnv.current)
    }

    /** Uses `env` instead of the process environment, and writes directives to `directives`. */
    public init(env: BuildEnv, directives!: Directives = Directives.stdout) {
        context = env
        this.directives = directives
    }

    public func file(path: Path): Build {
        sources.add(path)
        this
    }

    public func file(path: String): Build {
        file(Path(path))
    }

    public func files(paths: Iterable<Path>): Build {
        for (path in paths) {
            file(path)
        }
        this
    }

    public func files(paths: Iterable<String>): Build {
        for (path in paths) {
            file(path)
        }
        this
    }

    /** Adds an already compiled object to the library. */
    public func object(path: Path): Build {
        extraObjects.add(path)
        this
    }

    public func object(path: String): Build {
        object(Path(path))
    }

    public func include(dir: Path): Build {
        includeDirs.add(dir)
        this
    }

    public func include(dir: String): Build {
        include(Path(dir))
    }

    public func includes(dirs: Iterable<Path>): Build {
        for (dir in dirs) {
            include(dir)
        }
        this
    }

    public func includes(dirs: Iterable<String>): Build {
        for (dir in dirs) {
            include(dir)
        }
        this
    }

    /** Passes `-Dname` or `-Dname=value`. */
    public func define(name: String, value!: ?String = None): Build {
        defines.add((name, value))
        this
    }

    public func define(name: String, value: String): Build {
        define(name, value: value)
    }

    public func flag(flag: String): Build {
        flags.add(flag)
        this
    }

    /** Passes `flag` only if the compiler accepts it without a diagnostic. */
    public func flagIfSupported(flag: String): Build {
        optionalFlags.add(flag)
        this
    }

    /** Uses the C++ compiler and links the C++ runtime. */
    public func cpp(enabled: Bool): Build {
        isCpp = enabled
        this
    }

    /** Language standard, such as `c11` or `c++17`. */
    public func std(standard: String): Build {
        this.standard = standard
        this
    }

    /** C++ runtime to link; an empty string links none. */
    public func cppLinkStdlib(name: String): Build {
        cppRuntime = name
        this
    }

    /** One of `0`, `1`, `2`, `3`, `s`, `z`. */
    public func optLevel(level: String): Build {
        optimization = level
        this
    }

    public func optLevel(level: Int64): Build {
        optLevel(level.toString())
    }

    public func debug(enabled: Bool): Build {
        debugInfo = enabled
        this
    }

    /** Defaults to on, except for Windows and bare-metal targets. */
    public func pic(enabled: Bool): Build {
        positionIndependent = enabled
        this
    }

    /** `-Wall`; on by default unless `CFLAGS` or `CXXFLAGS` is set. */
    public func warnings(enabled: Bool): Build {
        wall = enabled
        this
    }

    /** `-Wextra`; on by default unless `CFLAGS` or `CXXFLAGS` is set. */
    public func extraWarnings(enabled: Bool): Build {
        wextra = enabled
        this
    }

    /** `-Werror` */
    public func warningsIntoErrors(enabled: Bool): Build {
        werror = enabled
        this
    }

    /** Passes `-static`. Ignored for Apple targets, which have no static C runtime. */
    public func staticCrt(enabled: Bool): Build {
        staticRuntime = enabled
        this
    }

    /** Same as `staticCrt`. */
    public func staticFlag(enabled: Bool): Build {
        staticCrt(enabled)
    }

    public func outDir(dir: Path): Build {
        outputDir = dir
        this
    }

    public func outDir(dir: String): Build {
        outDir(Path(dir))
    }

    public func target(triple: String): Build {
        targetTriple = triple
        this
    }

    public func host(triple: String): Build {
        hostTriple = triple
        this
    }

    /** Overrides compiler discovery; accepts the same syntax as `CC`. */
    public func compiler(command: String): Build {
        compilerCommand = command
        this
    }

    public func compiler(path: Path): Build {
        compiler(path.toString())
    }

    public func archiver(command: String): Build {
        archiverCommand = command
        this
    }

    public func archiver(path: Path): Build {
        archiver(path.toString())
    }

    /** Sets a variable in the environment of the compiler. */
    public func env(name: String, value: String): Build {
        childEnv[name] = value
        this
    }

    /** Whether to print `cjpm::*` directives; on by default. */
    public func cjpmMetadata(enabled: Bool): Build {
        printMetadata = enabled
        this
    }

    /** Same as `cjpmMetadata`. */
    public func emitMetadata(enabled: Bool): Build {
        cjpmMetadata(enabled)
    }

    /** Same as `cjpmMetadata`, for scripts ported from cc-rs. */
    public func cargoMetadata(enabled: Bool): Build {
        cjpmMetadata(enabled)
    }

    /** Locates the compiler and computes the flags `compile` would pass. */
    public func getCompiler(): Tool {
        openSession(toolchain()).tool
    }

    /** Locates the archiver `compile` would use. */
    public func getArchiver(): Path {
        let chain = toolchain()
        chain.findArchiver(archiverCommand, chain.findCompiler(isCpp, compilerCommand).path)
    }

    public func isFlagSupported(flag: String): Bool {
        openSession(toolchain()).probe.supports(flag)
    }

    /** Toolchain lookup for the configured target and host. */
    public func toolchain(): Toolchain {
        Toolchain(context, targetTriple ?? context.effectiveTarget(), hostTriple ?? context.host())
    }

    /** Like `compile`, but returns failures instead of throwing and does not print `cjpm::error`. */
    public func tryCompile(outputLibName: String): CompileResult {
        try {
            Compiled(build(outputLibName))
        } catch (e: CcException) {
            Failed(e)
        } catch (e: BuildEnvException) {
            Failed(CcException(e.message))
        } catch (e: IOException) {
            Failed(CcException(e.message))
        }
    }

    /**
     * Compiles the sources and archives them as `lib<outputLibName>.a` in the output
     * directory. Returns the path of the library and throws `CcException` on failure.
     */
    public func compile(outputLibName: String): Path {
        match (tryCompile(outputLibName)) {
            case Compiled(library) => library
            case Failed(e) =>
                if (printMetadata) {
                    directives.error(e.message)
                }
                throw e
        }
    }

    private func build(outputLibName: String): Path {
        let name = libraryName(outputLibName)
        if (sources.isEmpty() && extraObjects.isEmpty()) {
            throw CcException("no source files were given for library `${name}`")
        }
        let chain = toolchain()
        let session = openSession(chain)
        let archiver = chain.findArchiver(archiverCommand, session.tool.path)
        let results = session.compileAll()

        let objects = ArrayList<Path>()
        var key = Fnv.SEED
        for (result in results) {
            objects.add(result.object)
            key = Fnv.combine(Fnv.update(key, result.object.toString()), result.key)
        }
        for (path in extraObjects) {
            let object = resolve(path)
            if (!exists(object)) {
                throw CcException("object file `${object}` does not exist")
            }
            objects.add(object)
            key = Fnv.update(Fnv.update(key, object.toString()), File.readFrom(object))
        }
        let library = session.outDir.join("lib${name}.a")
        writeArchive(archiver, library, objects.toArray(), key, chain.target.isApple)
        if (printMetadata) {
            emitDirectives(name, chain, session.outDir, results)
        }
        library
    }

    private func emitDirectives(name: String, chain: Toolchain, outDir: Path, results: Array<ObjectResult>): Unit {
        directives.linkSearch(outDir, kind: SearchKind.Native)
        directives.linkLib(name, kind: LinkKind.Static)
        if (isCpp) {
            let runtime = cppRuntime ?? (chain.targetedVariable("CXXSTDLIB") ?? defaultCppRuntime(chain.target))
            if (!runtime.isEmpty()) {
                directives.linkLib(runtime)
            }
        }
        // Printing any rerun directive turns off cjpm's package-wide default, so the
        // headers found while compiling have to be listed along with the sources.
        let printed = HashSet<String>()
        for (source in sources) {
            if (printed.add(resolve(source).toString())) {
                directives.rerunIfChanged(source)
            }
        }
        for (object in extraObjects) {
            if (printed.add(resolve(object).toString())) {
                directives.rerunIfChanged(object)
            }
        }
        for (result in results) {
            for (input in result.inputs) {
                if (printed.add(input)) {
                    directives.rerunIfChanged(input)
                }
            }
        }
        for (variable in chain.consultedVariables) {
            directives.rerunIfEnvChanged(variable)
        }
    }

    private func resolve(path: Path): Path {
        if (path.isAbsolute()) {
            return path.normalize()
        }
        let base = match (context.get("CJPM_MANIFEST_DIR")) {
            case Some(dir) => Path(dir)
            case None => getWorkingDirectory()
        }
        base.join(path).normalize()
    }

    /** Applies the configuration of a `Build` to one located compiler. */
    private func openSession(chain: Toolchain): CompileSession {
        let candidate = chain.findCompiler(isCpp, compilerCommand)
        let out = resolve(outputDir ?? context.outDir())
        ensureDir(out)
        let level = optimization ?? context.optLevel()
        if (!["0", "1", "2", "3", "s", "z"].contains(level)) {
            throw CcException("optimization level must be one of 0, 1, 2, 3, s, z, got `${level}`")
        }
        let settings = FlagSettings(
            cpp: isCpp,
            standard: standard,
            optLevel: level,
            debug: debugInfo ?? context.isDebug(),
            pic: positionIndependent ?? (chain.target.os != "windows" && chain.target.os != "none"),
            warnings: wall,
            extraWarnings: wextra,
            warningsIntoErrors: werror,
            staticCrt: staticRuntime,
            includes: includeDirs |> map {dir: Path => resolve(dir).toString()} |> collectArray,
            defines: defines.toArray(),
            flags: flags.toArray(),
            optionalFlags: optionalFlags.toArray()
        )
        let jobs = if (context.get("NUM_JOBS").isSome()) {
            context.numJobs()
        } else {
            1
        }
        let inputs = ArrayList<Path>()
        for (source in sources) {
            let path = resolve(source)
            if (!inputs.contains(path)) {
                inputs.add(path)
            }
        }
        CompileSession(chain, candidate, settings, out, inputs.toArray(), jobs, childEnv, warn)
    }

    private func warn(text: String): Unit {
        if (printMetadata) {
            directives.warning(text)
        }
    }

    private static func libraryName(text: String): String {
        let name = if (text.startsWith("lib") && text.endsWith(".a")) {
            text["lib".size..text.size - ".a".size]
        } else {
            text
        }
        if (name.isEmpty() || name.contains("/") || name.contains("\\")) {
            throw CcException("`${text}` is not a library name")
        }
        name
    }

    private static func defaultCppRuntime(target: TargetInfo): String {
        match (target.os) {
            case "macos" | "ios" | "ohos" | "wasi" => "c++"
            case "android" => "c++_shared"
            case "none" => ""
            case _ => "stdc++"
        }
    }
}
