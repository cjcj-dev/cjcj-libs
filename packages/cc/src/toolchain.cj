package cc

import build_env.*
import shlex.{split, splitWindows}
import std.collection.*
import std.fs.*

/** Programs that take a compiler command as their arguments. */
private let LAUNCHERS = ["ccache", "sccache", "distcc", "icecc", "cachepot", "buildcache"]

/** A compiler before its flags are computed. */
struct CompilerCandidate {
    CompilerCandidate(
        let path: Path,
        let wrapper!: ?Path = None,
        /** Arguments that came with the command, as in `CC="clang -m32"`. */
        let extraArgs!: Array<String> = Array<String>()
    ) {}
}

/** Locates compilers, archivers and platform SDKs for one target. */
public class Toolchain {
    public let target: TargetInfo
    public let host: TargetInfo
    private let env: BuildEnv
    private let variables: TargetVariables

    public init(env: BuildEnv, target: String, host: String) {
        this.env = env
        this.variables = TargetVariables(env, target, host)
        this.target = variables.target
        this.host = variables.host
        if (this.target.env == "msvc") {
            throw CcException("target `${target}` uses the MSVC ABI, which is not supported; use a MinGW target")
        }
    }

    public prop isCross: Bool {
        get() {
            variables.isCross
        }
    }

    /** Names of the variables read so far, for `rerun-if-env-changed`. */
    public prop consultedVariables: Array<String> {
        get() {
            variables.consulted
        }
    }

    /** Non-empty value of exactly `name`. */
    public func variable(name: String): ?String {
        variables.exact(name)
    }

    /** Value of `name`, preferring its target-specific spellings. */
    public func targetedVariable(name: String): ?String {
        variables.targeted(name)
    }

    /** Android NDK root, if configured. */
    public func androidNdk(): ?Path {
        firstDirectory(["ANDROID_NDK_HOME", "ANDROID_NDK_ROOT", "NDK_HOME"])
    }

    /** Android API level from the triple, `ANDROID_PLATFORM` or the default 21. */
    public func androidApi(): String {
        if (let Some(version) <- target.osVersion) {
            return version
        }
        match (variable("ANDROID_PLATFORM")) {
            case Some(v) => if (v.startsWith("android-")) {
                v["android-".size..]
            } else {
                v
            }
            case None => "21"
        }
    }

    /** The `native` directory of the OpenHarmony SDK, if configured. */
    public func ohosNative(): ?Path {
        for (name in ["OHOS_SDK_NATIVE", "OHOS_NDK_HOME", "OHOS_SDK_HOME"]) {
            if (let Some(v) <- variable(name)) {
                for (dir in [Path(v), Path(v).join("native")]) {
                    if (exists(dir.join("sysroot"))) {
                        return dir
                    }
                }
            }
        }
        None
    }

    public func wasiSdk(): ?Path {
        firstDirectory(["WASI_SDK_PATH", "WASI_SDK_DIR"])
    }

    public func wasiSysroot(): ?Path {
        if (let Some(v) <- variable("WASI_SYSROOT")) {
            return Path(v)
        }
        match (wasiSdk()) {
            case Some(sdk) => sdk.join("share/wasi-sysroot")
            case None => None
        }
    }

    /** Xcode SDK path from `SDKROOT`, or from `xcrun` on an Apple host. */
    public func appleSysroot(): ?Path {
        if (let Some(v) <- variable("SDKROOT")) {
            return Path(v)
        }
        if (!host.isApple) {
            return None
        }
        let sdk = if (target.os == "macos") {
            "macosx"
        } else if (target.env == "sim") {
            "iphonesimulator"
        } else {
            "iphoneos"
        }
        capture("xcrun", ["--sdk", sdk, "--show-sdk-path"])
    }

    /** Minimum OS version for Apple targets. */
    public func appleDeploymentTarget(): String {
        let name = if (target.os == "ios") {
            "IPHONEOS_DEPLOYMENT_TARGET"
        } else {
            "MACOSX_DEPLOYMENT_TARGET"
        }
        if (let Some(v) <- variable(name)) {
            return v
        }
        // The number in `darwin22` is a kernel version, not a macOS version.
        if (!target.triple.contains("darwin")) {
            if (let Some(v) <- target.osVersion) {
                return v
            }
        }
        match ((target.os, target.arch)) {
            case ("ios", _) => "12.0"
            case (_, "aarch64") => "11.0"
            case _ => "10.12"
        }
    }

    /** Target triple in the spelling Clang expects. */
    public func clangTriple(): String {
        let arch = target.triple.split("-")[0]
        match (target.os) {
            case "android" =>
                let abi = if (target.arch == "arm") {
                    "armv7a-linux-androideabi"
                } else if (target.arch == "x86") {
                    "i686-linux-android"
                } else {
                    "${target.arch}-linux-android"
                }
                abi + androidApi()
            case "ohos" => "${arch}-linux-ohos"
            case "macos" => "${appleArch()}-apple-macosx${appleDeploymentTarget()}"
            case "ios" =>
                let suffix = if (target.env == "sim") {
                    "-simulator"
                } else {
                    ""
                }
                "${appleArch()}-apple-ios${appleDeploymentTarget()}${suffix}"
            case _ => target.triple
        }
    }

    /** Architecture name used by Apple tools. */
    public func appleArch(): String {
        if (target.arch == "aarch64") {
            "arm64"
        } else {
            target.arch
        }
    }

    func findCompiler(cpp: Bool, explicit: ?String): CompilerCandidate {
        let variableName = if (cpp) {
            "CXX"
        } else {
            "CC"
        }
        let configured = match (explicit) {
            case Some(v) => Some(v)
            case None => targetedVariable(variableName)
        }
        if (let Some(command) <- configured) {
            return parseCompiler(command)
        }
        let tried = ArrayList<String>()
        for (name in compilerNames(cpp)) {
            if (let Some(found) <- locate(name)) {
                return CompilerCandidate(found)
            }
            tried.add(name)
        }
        throw CcException("no ${if (cpp) { "C++" } else { "C" }} compiler found for `${target.triple}`; tried " +
            "${String.join(tried.toArray(), delimiter: ", ")}. Set `${variableName}` or " +
            "`${variableName}_${target.triple.replace("-", "_")}` to the compiler to use")
    }

    func findArchiver(explicit: ?String, compiler: Path): Path {
        let configured = match (explicit) {
            case Some(v) => Some(v)
            case None => match (targetedVariable("AR")) {
                case Some(v) => Some(v)
                case None => variable("CJPM_AR")
            }
        }
        if (let Some(name) <- configured) {
            return locate(name) ?? throw CcException("archiver `${name}` was not found or is not executable")
        }
        let names = ArrayList<String>()
        if (let Some(bin) <- sdkBin()) {
            names.add(bin.join("llvm-ar").toString())
        }
        if (isCross) {
            for (prefix in crossPrefixes()) {
                names.add(prefix + "-ar")
            }
        }
        if (isCross && !target.isApple) {
            names.add(all: ["llvm-ar", "ar"])
        } else if (isCross) {
            // GNU ar cannot index Mach-O members.
            names.add("llvm-ar")
        } else {
            names.add(all: ["ar", "llvm-ar"])
        }
        let sibling = compiler.parent.join("llvm-ar")
        names.add(sibling.toString())
        for (name in names) {
            if (let Some(found) <- locate(name)) {
                return found
            }
        }
        throw CcException("no archiver found for `${target.triple}`; tried " +
            "${String.join(names.toArray(), delimiter: ", ")}. Set `AR` to the archiver to use")
    }

    /** Names to try, most specific first. */
    private func compilerNames(cpp: Bool): Array<String> {
        let clang = if (cpp) {
            "clang++"
        } else {
            "clang"
        }
        let gcc = if (cpp) {
            "g++"
        } else {
            "gcc"
        }
        let names = ArrayList<String>()
        if (let Some(bin) <- sdkBin()) {
            if (target.os == "android") {
                names.add(bin.join("${clangTriple()}-${clang}").toString())
            }
            names.add(bin.join(clang).toString())
            return names.toArray()
        }
        if (isCross) {
            for (prefix in crossPrefixes()) {
                names.add("${prefix}-${gcc}")
                names.add("${prefix}-${clang}")
            }
            if (target.env == "musl" && target.arch == host.arch && !cpp) {
                names.add("musl-gcc")
            }
            names.add(clang)
        } else if (host.os == "windows") {
            names.add(all: ["${mingwArch()}-w64-mingw32-${gcc}", gcc, clang])
        } else if (cpp) {
            names.add(all: ["c++", clang, gcc])
        } else {
            names.add(all: ["cc", clang, gcc])
        }
        names.toArray()
    }

    /** Compiler directory of the platform SDK that serves the target. */
    private func sdkBin(): ?Path {
        match (target.os) {
            case "android" => match (androidNdk()) {
                case Some(ndk) => ndkBin(ndk)
                case None => None
            }
            case "ohos" => match (ohosNative()) {
                case Some(native) => native.join("llvm/bin")
                case None => None
            }
            case "wasi" => match (wasiSdk()) {
                case Some(sdk) => sdk.join("bin")
                case None => None
            }
            case _ => None
        }
    }

    private func ndkBin(ndk: Path): ?Path {
        let prebuilt = ndk.join("toolchains/llvm/prebuilt")
        if (!exists(prebuilt)) {
            throw CcException("`${ndk}` is not an Android NDK: `toolchains/llvm/prebuilt` is missing")
        }
        for (entry in Directory.readFrom(prebuilt)) {
            let bin = prebuilt.join(entry.name).join("bin")
            if (exists(bin)) {
                return bin
            }
        }
        None
    }

    /** Conventional prefixes of GNU cross toolchains for the target. */
    private func crossPrefixes(): Array<String> {
        let prefixes = ArrayList<String>()
        if (let Some(v) <- variable("CROSS_COMPILE")) {
            prefixes.add(if (v.endsWith("-")) { v[0..v.size - 1] } else { v })
        }
        let arch = if (target.arch == "x86") {
            "i686"
        } else {
            target.arch
        }
        match ((target.os, target.env)) {
            case ("windows", _) => prefixes.add("${mingwArch()}-w64-mingw32")
            case ("linux", env) where arch == "arm" =>
                let libc = if (env == "musl") {
                    "musl"
                } else {
                    "gnu"
                }
                let float = if (target.triple.endsWith("hf")) {
                    "hf"
                } else {
                    ""
                }
                prefixes.add("arm-linux-${libc}eabi${float}")
            case ("linux", "musl") => prefixes.add("${arch}-linux-musl")
            case ("linux", _) => prefixes.add("${arch}-linux-gnu")
            case ("none", _) where arch == "arm" => prefixes.add("arm-none-eabi")
            case ("none", _) where arch == "aarch64" => prefixes.add("aarch64-none-elf")
            case _ => ()
        }
        if (!prefixes.contains(target.triple)) {
            prefixes.add(target.triple)
        }
        prefixes.toArray()
    }

    private func mingwArch(): String {
        if (target.arch == "x86") {
            "i686"
        } else {
            target.arch
        }
    }

    /** Accepts a program, a program with arguments, or a launcher followed by a compiler. */
    private func parseCompiler(command: String): CompilerCandidate {
        if (let Some(whole) <- locate(command)) {
            return CompilerCandidate(whole)
        }
        let words = commandWords(command, "compiler command")
        if (words.isEmpty() || words[0].isEmpty()) {
            throw CcException("the configured compiler command is blank")
        }
        if (words.size > 1 && LAUNCHERS.contains(Path(words[0]).fileNameWithoutExtension)) {
            return CompilerCandidate(mustLocate(words[1]), wrapper: mustLocate(words[0]), extraArgs: words[2..])
        }
        CompilerCandidate(mustLocate(words[0]), extraArgs: words[1..])
    }

    func commandWords(text: String, label: String): Array<String> {
        // Environment values are argument lists, not shell scripts: keep literal '#'.
        let words = if (host.os == "windows") {
            splitWindows(text)
        } else {
            split(text, comments: false)
        }
        words ?? throw CcException("invalid quoting, escape or NUL in ${label}")
    }

    private func mustLocate(name: String): Path {
        locate(name) ?? throw CcException("compiler `${name}` was not found or is not executable")
    }

    private func locate(name: String): ?Path {
        findExecutable(name, searchPath: env.get("PATH"))
    }

    private func firstDirectory(names: Array<String>): ?Path {
        for (name in names) {
            if (let Some(v) <- variable(name)) {
                if (exists(v)) {
                    return Path(v)
                }
            }
        }
        None
    }

    private func capture(program: String, arguments: Array<String>): ?Path {
        match (locate(program)) {
            case Some(path) =>
                let output = runCommand(path.toString(), arguments)
                let text = output.stdout.trimAscii()
                if (output.success && !text.isEmpty()) {
                    Path(text)
                } else {
                    None
                }
            case None => None
        }
    }
}
