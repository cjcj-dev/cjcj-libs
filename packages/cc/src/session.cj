package cc

import build_env.*
import std.collection.*
import std.env.*
import std.fs.*
import std.sync.*

struct FlagSettings {
    FlagSettings(
        let cpp!: Bool,
        let standard!: ?String,
        let optLevel!: String,
        let debug!: Bool,
        let pic!: Bool,
        let warnings!: ?Bool,
        let extraWarnings!: ?Bool,
        let warningsIntoErrors!: Bool,
        let staticCrt!: Bool,
        let includes!: Array<String>,
        let defines!: Array<(String, ?String)>,
        let flags!: Array<String>,
        let optionalFlags!: Array<String>
    ) {}
}

struct ObjectResult {
    ObjectResult(let object: Path, let key: UInt64, let inputs: Array<String>) {}
}

/** Runs one configured compiler over a list of sources. */
class CompileSession {
    let outDir: Path
    let probe: CompilerProbe
    let tool: Tool
    private let sources: Array<Path>
    private let jobs: Int64
    private let childEnv: Map<String, String>
    private let warn: (String) -> Unit
    private let commonKey: UInt64
    private let cache = ObjectCache()

    init(chain: Toolchain, candidate: CompilerCandidate, settings: FlagSettings, outDir: Path, sources: Array<Path>,
        jobs: Int64, childEnv: Map<String, String>, warn: (String) -> Unit) {
        let compilerProbe = CompilerProbe(chain, candidate, settings.cpp, outDir, childEnv)
        let base = ArrayList<String>(candidate.extraArgs)
        base.add(all: compilerProbe.targetArgs)
        let flags = ArrayList<String>(base)
        flags.add(all: compileFlags(chain, compilerProbe, settings))
        this.outDir = outDir
        this.probe = compilerProbe
        this.tool = Tool(candidate.path, candidate.wrapper, compilerProbe.family, base.toArray(), flags.toArray())
        this.sources = sources
        this.jobs = jobs
        this.childEnv = childEnv
        this.warn = warn
        this.commonKey = environmentKey(candidate, childEnv)
    }

    /** Compiles stale objects with up to `jobs` processes; results keep the order of the sources. */
    func compileAll(): Array<ObjectResult> {
        let results = Array<?ObjectResult>(sources.size, repeat: None)
        let errors = ArrayList<Exception>()
        let lock = Mutex()
        let next = AtomicInt64(0)
        let failed = AtomicBool(false)
        let workers = ArrayList<Future<Unit>>()
        for (_ in 0..min(jobs, sources.size)) {
            workers.add(spawn {
                while (!failed.load()) {
                    let index = next.fetchAdd(1)
                    if (index >= sources.size) {
                        break
                    }
                    try {
                        results[index] = compileOne(sources[index])
                    } catch (e: Exception) {
                        failed.store(true)
                        synchronized(lock) {
                            errors.add(e)
                        }
                    }
                }
            })
        }
        for (worker in workers) {
            worker.get()
        }
        if (!errors.isEmpty()) {
            throw errors[0]
        }
        Array<ObjectResult>(results.size, {i: Int64 => results[i].getOrThrow()})
    }

    private func compileOne(source: Path): ObjectResult {
        if (!exists(source)) {
            throw CcException("source file `${source}` does not exist")
        }
        // The directory hash keeps `a/util.c` and `b/util.c` apart.
        let directory = Fnv.hex(Fnv.update(Fnv.SEED, source.parent.toString()))
        let object = outDir.join("${directory}-${source.fileName}.o")
        let depfile = Path(object.toString() + ".d")
        let assembly = source.extensionName == "s" || source.extensionName == "S"
        let requestDeps = source.extensionName != "s"

        let arguments = ArrayList<String>()
        for (argument in tool.args) {
            // Language and warning options do not apply to the assembler; `-Wa,` and `-Wp,` do.
            let isWarning = argument.startsWith("-W") && !argument.startsWith("-Wa,") && !argument.startsWith("-Wp,")
            if (assembly && (argument.startsWith("-std=") || isWarning)) {
                continue
            }
            arguments.add(argument)
        }
        if (requestDeps) {
            arguments.add(all: ["-MD", "-MF", depfile.toString()])
        }
        arguments.add(all: ["-c", source.toString(), "-o", object.toString()])

        var fingerprint = commonKey
        for (argument in arguments) {
            fingerprint = Fnv.update(fingerprint, argument)
        }
        // Even for .S the preprocessor does not see assembler .include directives.
        if (!assembly && exists(depfile)) {
            let inputs = readInputs(source, depfile)
            if (let Some(key) <- cache.key(fingerprint, inputs) && cache.matches(object, key)) {
                return ObjectResult(object, key, inputs)
            }
        }
        cache.invalidate(object)
        if (requestDeps) {
            removeIfExists(depfile)
        }
        let (program, all) = invocation(tool.path, tool.wrapper, [arguments.toArray()])
        let output = runCommand(program, all, environment: childEnv)
        if (!output.success) {
            throw CcException("compiling `${source}` failed with exit code ${output.exitCode}:\n" +
                "${describeCommand(program, all)}\n${output.stderr}")
        }
        if (!output.stderr.isEmpty()) {
            warn(output.stderr)
        }
        let inputs = if (requestDeps) { readInputs(source, depfile) } else { Array<String>() }
        if (!assembly && let Some(key) <- cache.key(fingerprint, inputs)) {
            cache.store(object, key)
            return ObjectResult(object, key, inputs)
        }
        // Without a complete input list only the new object can identify the archive member.
        ObjectResult(object, Fnv.update(fingerprint, File.readFrom(object)), inputs)
    }

    private static func readInputs(source: Path, depfile: Path): Array<String> {
        let paths = try {
            let info = FileInfo(depfile)
            if (!info.isRegular() || !info.canRead()) {
                return []
            }
            let text = String.fromUtf8(File.readFrom(depfile))
            if (text.contains("\0")) {
                return []
            }
            parseDepfile(text)
        } catch (_: FSException | IllegalArgumentException) {
            return []
        }
        let inputs = ArrayList<String>()
        let cwd = getWorkingDirectory()
        for (name in paths) {
            let path = Path(name)
            let absolute = if (path.isAbsolute()) { path } else { cwd.join(path) }
            inputs.add(absolute.normalize().toString())
        }
        let expected = if (source.isAbsolute()) { source } else { cwd.join(source) }
        if (!inputs.contains(expected.normalize().toString())) {
            return []
        }
        inputs.toArray()
    }
}

/** Compiler flags apart from target selection. Environment flags come last so that users can override. */
private func compileFlags(chain: Toolchain, probe: CompilerProbe, settings: FlagSettings): Array<String> {
    let result = ArrayList<String>()
    let level = if (settings.optLevel == "z" && probe.family == ToolFamily.Gnu) {
        "s"
    } else {
        settings.optLevel
    }
    result.add("-O${level}")
    if (chain.target.os != "none") {
        result.add(all: ["-ffunction-sections", "-fdata-sections"])
    }
    if (settings.pic) {
        result.add("-fPIC")
    }
    if (settings.debug) {
        result.add(all: ["-g", "-fno-omit-frame-pointer"])
    }
    if (settings.staticCrt && !chain.target.isApple) {
        result.add("-static")
    }
    if (let Some(standard) <- settings.standard) {
        result.add("-std=${standard}")
    }
    let variable = if (settings.cpp) {
        "CXXFLAGS"
    } else {
        "CFLAGS"
    }
    let fromEnv = chain.targetedVariable(variable)
    if (settings.warnings ?? fromEnv.isNone()) {
        result.add("-Wall")
    }
    if (settings.extraWarnings ?? fromEnv.isNone()) {
        result.add("-Wextra")
    }
    for (dir in settings.includes) {
        result.add(all: ["-I", dir])
    }
    for ((name, value) in settings.defines) {
        match (value) {
            case Some(v) => result.add("-D${name}=${v}")
            case None => result.add("-D${name}")
        }
    }
    result.add(all: settings.flags)
    for (flag in settings.optionalFlags) {
        if (probe.supports(flag)) {
            result.add(flag)
        }
    }
    if (settings.warningsIntoErrors) {
        result.add("-Werror")
    }
    if (let Some(text) <- fromEnv) {
        result.add(all: chain.commandWords(text, variable))
    }
    result.toArray()
}

/** Hash of everything besides the arguments that influences an object: the compiler and its environment. */
private func environmentKey(compiler: CompilerCandidate, childEnv: Map<String, String>): UInt64 {
    var h = toolKey(Fnv.SEED, compiler.path)
    if (let Some(wrapper) <- compiler.wrapper) {
        h = toolKey(h, wrapper)
    }
    for (name in ["CPATH", "C_INCLUDE_PATH", "CPLUS_INCLUDE_PATH"]) {
        h = Fnv.update(h, childEnv.get(name) ?? (getVariable(name) ?? ""))
    }
    for ((name, value) in childEnv) {
        h = Fnv.update(Fnv.update(h, name), value)
    }
    h
}
