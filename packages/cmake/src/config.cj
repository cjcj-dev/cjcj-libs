package cmake

import build_env.*
import cc.*
import fs_glob.*
import std.collection.*
import std.env.*
import std.fs.*

/** Configuring or building a CMake project failed. */
public class CMakeException <: Exception {
    public init(message: String) {
        super(message)
    }

    protected override func getClassName(): String {
        "CMakeException"
    }
}

/**
 * Configures, builds and installs a CMake project.
 *
 * ```
 * let prefix = Config("vendor/zlib").define("BUILD_SHARED_LIBS", "OFF").build()
 * linkSearch(prefix.join("lib"), kind: SearchKind.Native)
 * linkLib("z", kind: LinkKind.Static)
 * ```
 *
 * Settings that are not given come from the build-script environment. A relative
 * project path is resolved against `CJPM_MANIFEST_DIR`.
 */
public class Config {
    private let context: BuildEnv
    private let directives: Directives
    private let source: Path
    private let defines = ArrayList<(String, String)>()
    private let cflags = ArrayList<String>()
    private let cxxflags = ArrayList<String>()
    private let asmflags = ArrayList<String>()
    private let undefined = ArrayList<String>()
    private var reconfigure = true
    private let configureArgs = ArrayList<String>()
    private let buildArgs = ArrayList<String>()
    private let childEnv = HashMap<String, String>()
    private var buildProfile: ?String = None
    private var generatorName: ?String = None
    private var targetName: ?String = None
    private var skipTarget = false
    private var outputDir: ?Path = None
    private var targetTriple: ?String = None
    private var hostTriple: ?String = None
    private var staticRuntime = false
    private var verbose = false

    public init(path: Path) {
        this(path, BuildEnv.current)
    }

    public init(path: String) {
        this(Path(path))
    }

    /** Uses `env` instead of the process environment, and writes directives to `directives`. */
    public init(path: Path, env: BuildEnv, directives!: Directives = Directives.stdout) {
        source = path
        context = env
        this.directives = directives
    }

    /** Passes `-Dname=value`. Overrides any value this class would choose itself. */
    public func define(name: String, value: String): Config {
        undefined.removeIf {other: String => other == name}
        defines.add((name, value))
        this
    }

    public func define(name: String, value: Bool): Config {
        define(name, if (value) { "ON" } else { "OFF" })
    }

    /** `CMAKE_BUILD_TYPE`; derived from `OPT_LEVEL` and `DEBUG` by default. */
    public func profile(name: String): Config {
        buildProfile = name
        this
    }

    /** Generator name; defaults to `CMAKE_GENERATOR`, then Ninja when it is installed. */
    public func generator(name: String): Config {
        generatorName = name
        this
    }

    /** Target to build instead of `install`. */
    public func buildTarget(name: String): Config {
        targetName = name
        this
    }

    /** Builds the default target and installs nothing. */
    public func noBuildTarget(enabled: Bool): Config {
        skipTarget = enabled
        this
    }

    public func cflag(flag: String): Config {
        cflags.add(flag)
        this
    }

    public func cxxflag(flag: String): Config {
        cxxflags.add(flag)
        this
    }

    /** Flag for assembly files; the project must enable the `ASM` language. */
    public func asmflag(flag: String): Config {
        asmflags.add(flag)
        this
    }

    /**
     * Passes `-Uname`, which removes the variable from the cache of an earlier run, and drops
     * the value given before or chosen by this class.
     */
    public func undefine(name: String): Config {
        defines.removeIf {entry: (String, String) => entry[0] == name}
        undefined.add(name)
        this
    }

    /**
     * Whether to run the configure step even if the build tree is configured already; on by
     * default. When off, changed settings have no effect until the build tree is removed.
     */
    public func alwaysConfigure(enabled: Bool): Config {
        reconfigure = enabled
        this
    }

    /** Install prefix; the build tree goes to its `build` subdirectory. */
    public func outDir(dir: Path): Config {
        outputDir = dir
        this
    }

    public func outDir(dir: String): Config {
        outDir(Path(dir))
    }

    public func target(triple: String): Config {
        targetTriple = triple
        this
    }

    public func host(triple: String): Config {
        hostTriple = triple
        this
    }

    /** Links executables with `-static`. Ignored for Apple targets. */
    public func staticCrt(enabled: Bool): Config {
        staticRuntime = enabled
        this
    }

    /** Prints compiler command lines and the output of CMake to stderr. */
    public func veryVerbose(enabled: Bool): Config {
        verbose = enabled
        this
    }

    /** Extra argument for the configure step. */
    public func configureArg(argument: String): Config {
        configureArgs.add(argument)
        this
    }

    /** Extra argument for the native build tool. */
    public func buildArg(argument: String): Config {
        buildArgs.add(argument)
        this
    }

    /** Sets a variable in the environment of CMake. */
    public func env(name: String, value: String): Config {
        childEnv[name] = value
        this
    }

    /** Builds the project and returns the install prefix. Throws `CMakeException` on failure. */
    public func build(): Path {
        let project = resolve(source)
        if (!exists(project.join("CMakeLists.txt"))) {
            throw CMakeException("`${project}` has no CMakeLists.txt")
        }
        let prefix = resolve(outputDir ?? context.outDir())
        let buildDir = ensureDir(prefix.join("build"))
        let chain = Toolchain(context, targetTriple ?? context.target(), hostTriple ?? context.host())
        let program = locateCMake(chain)
        let chosenGenerator = selectGenerator(chain)

        dropStaleCache(buildDir, project, chosenGenerator)
        if (reconfigure || !exists(buildDir.join("CMakeCache.txt"))) {
            run(program, configureCommand(chain, project, prefix, buildDir, chosenGenerator))
        }
        run(program, buildCommand(buildDir))

        // Only metadata is printed. A rerun directive here would turn off cjpm's
        // package-wide change detection, and the CMake sources are not known.
        if (context.manifestLinks().isSome()) {
            directives.metadata("root", prefix.toString())
        }
        prefix
    }

    func configureCommand(chain: Toolchain, project: Path, prefix: Path, buildDir: Path,
        chosenGenerator: ?String): Array<String> {
        let arguments = ArrayList<String>(["-S", project.toString(), "-B", buildDir.toString()])
        if (let Some(name) <- chosenGenerator) {
            arguments.add(all: ["-G", name])
        }
        let settings = CacheEntries(defines)
        let toolchainFile = platformSettings(chain, settings)
        compilerSettings(chain, prefix, settings, toolchainFile)
        settings.fallback("CMAKE_INSTALL_PREFIX", prefix.toString())
        settings.fallback("CMAKE_INSTALL_LIBDIR", "lib")
        settings.fallback("CMAKE_BUILD_TYPE", effectiveProfile())
        if (chain.target.os != "windows" && chain.target.os != "none") {
            settings.fallback("CMAKE_POSITION_INDEPENDENT_CODE", "ON")
        }
        if (staticRuntime && !chain.target.isApple) {
            settings.fallback("CMAKE_EXE_LINKER_FLAGS", "-static")
        }
        if (verbose) {
            settings.fallback("CMAKE_VERBOSE_MAKEFILE", "ON")
        }
        for (name in undefined) {
            arguments.add("-U${name}")
        }
        arguments.add(all: settings.arguments(except: undefined))
        arguments.add(all: configureArgs)
        arguments.toArray()
    }

    func buildCommand(buildDir: Path): Array<String> {
        let arguments = ArrayList<String>(["--build", buildDir.toString(), "--config", effectiveProfile()])
        if (context.get("NUM_JOBS").isSome()) {
            arguments.add(all: ["--parallel", context.numJobs().toString()])
        }
        if (!skipTarget) {
            arguments.add(all: ["--target", targetName ?? "install"])
        }
        if (!buildArgs.isEmpty()) {
            arguments.add("--")
            arguments.add(all: buildArgs)
        }
        arguments.toArray()
    }

    func effectiveProfile(): String {
        if (let Some(name) <- buildProfile) {
            return name
        }
        match ((context.optLevel(), context.isDebug())) {
            case ("0", _) => "Debug"
            case (_, true) => "RelWithDebInfo"
            case ("s", false) | ("z", false) => "MinSizeRel"
            case _ => "Release"
        }
    }

    /** Adds the variables that select the platform; returns whether a toolchain file is in charge. */
    private func platformSettings(chain: Toolchain, settings: CacheEntries): Bool {
        if (settings.has("CMAKE_TOOLCHAIN_FILE")) {
            return true
        }
        if (let Some(file) <- chain.targetedVariable("CMAKE_TOOLCHAIN_FILE")) {
            settings.fallback("CMAKE_TOOLCHAIN_FILE", file)
            return true
        }
        let target = chain.target
        if (let Some(sysroot) <- chain.targetedVariable("CMAKE_SYSROOT")) {
            settings.fallback("CMAKE_SYSROOT", sysroot)
        }
        match (target.os) {
            case "android" =>
                let ndk = chain.androidNdk() ?? throw CMakeException(
                    "building for Android needs the NDK; set `ANDROID_NDK_HOME`")
                settings.fallback("CMAKE_TOOLCHAIN_FILE", ndk.join("build/cmake/android.toolchain.cmake").toString())
                settings.fallback("ANDROID_ABI", mobileAbi(target))
                settings.fallback("ANDROID_PLATFORM", "android-${chain.androidApi()}")
                true
            case "ohos" =>
                let native = chain.ohosNative() ?? throw CMakeException(
                    "building for OpenHarmony needs its native SDK; set `OHOS_SDK_NATIVE`")
                settings.fallback("CMAKE_TOOLCHAIN_FILE", native.join("build/cmake/ohos.toolchain.cmake").toString())
                settings.fallback("OHOS_ARCH", mobileAbi(target))
                true
            case "wasi" =>
                if (let Some(sdk) <- chain.wasiSdk()) {
                    let file = sdk.join("share/cmake/wasi-sdk.cmake")
                    if (exists(file)) {
                        settings.fallback("CMAKE_TOOLCHAIN_FILE", file.toString())
                        return true
                    }
                }
                settings.fallback("CMAKE_SYSTEM_NAME", "WASI")
                settings.fallback("CMAKE_SYSTEM_PROCESSOR", "wasm32")
                if (let Some(sysroot) <- chain.wasiSysroot()) {
                    settings.fallback("CMAKE_SYSROOT", sysroot.toString())
                }
                // Test executables cannot be linked without a complete WASI sysroot.
                settings.fallback("CMAKE_TRY_COMPILE_TARGET_TYPE", "STATIC_LIBRARY")
                false
            case "macos" | "ios" =>
                if (target.os == "ios") {
                    settings.fallback("CMAKE_SYSTEM_NAME", "iOS")
                } else if (!chain.host.isApple) {
                    settings.fallback("CMAKE_SYSTEM_NAME", "Darwin")
                }
                settings.fallback("CMAKE_OSX_ARCHITECTURES", chain.appleArch())
                settings.fallback("CMAKE_OSX_DEPLOYMENT_TARGET", chain.appleDeploymentTarget())
                if (let Some(sdk) <- chain.appleSysroot()) {
                    settings.fallback("CMAKE_OSX_SYSROOT", sdk.toString())
                }
                false
            case _ =>
                if (chain.isCross) {
                    settings.fallback("CMAKE_SYSTEM_NAME", systemName(target))
                    settings.fallback("CMAKE_SYSTEM_PROCESSOR", processorName(target))
                    if (target.os == "none") {
                        settings.fallback("CMAKE_TRY_COMPILE_TARGET_TYPE", "STATIC_LIBRARY")
                    }
                }
                false
        }
    }

    private func compilerSettings(chain: Toolchain, prefix: Path, settings: CacheEntries, toolchainFile: Bool): Unit {
        for ((language, cpp, extra) in [("C", false, cflags), ("CXX", true, cxxflags), ("ASM", false, asmflags)]) {
            let flags = ArrayList<String>()
            if (!toolchainFile) {
                let build = Build(context).cpp(cpp).cjpmMetadata(false).target(chain.target.triple)
                    .host(chain.host.triple).outDir(prefix.join("build")).optLevel("0").debug(false)
                try {
                    let tool = build.getCompiler()
                    // CMake assembles with the C compiler unless the project chooses otherwise.
                    if (language != "ASM") {
                        settings.fallback("CMAKE_${language}_COMPILER", tool.path.toString())
                        if (let Some(wrapper) <- tool.wrapper) {
                            settings.fallback("CMAKE_${language}_COMPILER_LAUNCHER", wrapper.toString())
                        }
                    }
                    flags.add(all: tool.targetArgs)
                } catch (e: CcException) {
                    // Only implicit C++ discovery is optional for C-only projects.
                    if (!cpp || chain.targetedVariable("CXX").isSome()) {
                        throw CMakeException(e.message)
                    }
                }
            }
            // CMake ignores these variables once CMAKE_<LANG>_FLAGS is set.
            if (let Some(text) <- chain.targetedVariable("${language}FLAGS")) {
                flags.add(text)
            }
            flags.add(all: extra)
            if (!flags.isEmpty()) {
                settings.fallback("CMAKE_${language}_FLAGS", String.join(flags.toArray(), delimiter: " "))
            }
        }
        if (chain.isCross && chain.target.os == "windows" && !toolchainFile) {
            let arch = if (chain.target.arch == "x86") {
                "i686"
            } else {
                chain.target.arch
            }
            if (let Some(windres) <- findExecutable("${arch}-w64-mingw32-windres", searchPath: context.get("PATH"))) {
                settings.fallback("CMAKE_RC_COMPILER", windres.toString())
            }
        }
    }

    private func selectGenerator(chain: Toolchain): ?String {
        if (let Some(name) <- generatorName) {
            return name
        }
        if (let Some(name) <- chain.targetedVariable("CMAKE_GENERATOR")) {
            return name
        }
        if (findExecutable("ninja", searchPath: context.get("PATH")).isSome()) {
            return "Ninja"
        }
        if (chain.host.os == "windows") {
            return "MinGW Makefiles" // The default would be Visual Studio.
        }
        None
    }

    private func locateCMake(chain: Toolchain): Path {
        let name = chain.targetedVariable("CMAKE") ?? "cmake"
        findExecutable(name, searchPath: context.get("PATH")) ?? throw CMakeException(
            "`${name}` was not found; install CMake or set `CMAKE` to its path")
    }

    private func run(program: Path, arguments: Array<String>): Unit {
        let output = runCommand(program.toString(), arguments, environment: childEnv)
        if (verbose) {
            getStdErr().write(output.stdout)
            getStdErr().write(output.stderr)
        }
        if (!output.success) {
            throw CMakeException("${describeCommand(program.toString(), arguments)} failed with exit code " +
                "${output.exitCode}:\n${output.stdout}\n${output.stderr}")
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
}

/** `-D` settings where explicit values win over fallbacks. */
class CacheEntries {
    private let entries = ArrayList<(String, String)>()
    private let names = HashSet<String>()

    init(explicit: Iterable<(String, String)>) {
        for ((name, value) in explicit) {
            entries.add((name, value))
            names.add(name)
        }
    }

    func has(name: String): Bool {
        names.contains(name)
    }

    func fallback(name: String, value: String): Unit {
        if (names.add(name)) {
            entries.add((name, value))
        }
    }

    func arguments(except!: ArrayList<String>): Array<String> {
        entries |> filter {entry: (String, String) => !except.contains(entry[0])} |> map {entry: (String, String) => "-D${entry[0]}=${entry[1]}"} |> collectArray
    }
}

/** CMake refuses to reuse a build tree after the source directory or generator changed. */
func dropStaleCache(buildDir: Path, project: Path, generator: ?String): Unit {
    let cache = buildDir.join("CMakeCache.txt")
    if (!exists(cache)) {
        return
    }
    for (line in String.fromUtf8(File.readFrom(cache)).split("\n")) {
        let text = line.trimAscii()
        let sourceChanged = text.startsWith("CMAKE_HOME_DIRECTORY:INTERNAL=") &&
            text != "CMAKE_HOME_DIRECTORY:INTERNAL=${canonicalize(project)}"
        let generatorChanged = match (generator) {
            case Some(name) =>
                text.startsWith("CMAKE_GENERATOR:INTERNAL=") && text != "CMAKE_GENERATOR:INTERNAL=${name}"
            case None => false
        }
        if (sourceChanged || generatorChanged) {
            remove(buildDir, recursive: true)
            ensureDir(buildDir)
            return
        }
    }
}

private func systemName(target: TargetInfo): String {
    match (target.os) {
        case "linux" => "Linux"
        case "windows" => "Windows"
        case _ => "Generic"
    }
}

private func processorName(target: TargetInfo): String {
    match ((target.os, target.arch)) {
        case ("windows", "x86_64") => "AMD64"
        case ("windows", "aarch64") => "ARM64"
        case (_, "x86") => "i686"
        case (_, arch) => arch
    }
}

private func mobileAbi(target: TargetInfo): String {
    match (target.arch) {
        case "aarch64" => "arm64-v8a"
        case "arm" => "armeabi-v7a"
        case arch => arch
    }
}
