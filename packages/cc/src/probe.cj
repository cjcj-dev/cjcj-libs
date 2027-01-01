package cc

import build_env.*
import fs_glob.*
import std.collection.*
import std.fs.*

/** Answers questions about a compiler by running it on small inputs. */
class CompilerProbe {
    let family: ToolFamily
    let targetArgs: Array<String>
    private let candidate: CompilerCandidate
    private let workDir: Path
    private let extension: String
    private let childEnv: Map<String, String>
    private let answers = HashMap<String, Bool>()

    init(chain: Toolchain, candidate: CompilerCandidate, cpp: Bool, outDir: Path, childEnv: Map<String, String>) {
        let ext = if (cpp) {
            "cpp"
        } else {
            "c"
        }
        let detected = detectFamily(candidate, outDir, ext, childEnv)
        this.candidate = candidate
        this.workDir = outDir
        this.extension = ext
        this.childEnv = childEnv
        this.family = detected
        this.targetArgs = targetFlags(chain, candidate, detected)
    }

    /** True if the compiler accepts `flag` and prints no diagnostic for it. */
    func supports(flag: String): Bool {
        if (let Some(known) <- answers.get(flag)) {
            return known
        }
        let source = workDir.join("flag_check.${extension}")
        writeIfChanged(source, "int main(void) { return 0; }\n")
        let object = workDir.join("flag_check.${Fnv.hex(Fnv.update(Fnv.SEED, flag))}.o")
        let arguments = ArrayList<String>(targetArgs)
        if (family == ToolFamily.Clang) {
            arguments.add("-Wno-unused-command-line-argument")
        }
        arguments.add(all: ["-Werror", flag, "-c", source.toString(), "-o", object.toString()])
        let (program, all) = invocation(candidate.path, candidate.wrapper, [candidate.extraArgs, arguments.toArray()])
        let output = runCommand(program, all, environment: childEnv)
        removeIfExists(object)
        let supported = output.success && output.stderr.trimAscii().isEmpty()
        answers[flag] = supported
        supported
    }
}

private func detectFamily(candidate: CompilerCandidate, outDir: Path, extension: String,
    childEnv: Map<String, String>): ToolFamily {
    let source = outDir.join("compiler_family.${extension}")
    writeIfChanged(source, "#ifdef __clang__\nfamily_is_clang\n#elif defined(__GNUC__)\nfamily_is_gnu\n#endif\n")
    let (program, arguments) = invocation(candidate.path, candidate.wrapper,
        [candidate.extraArgs, ["-E", source.toString()]])
    let output = runCommand(program, arguments, environment: childEnv)
    if (output.stdout.contains("family_is_clang")) {
        return ToolFamily.Clang
    }
    if (output.stdout.contains("family_is_gnu")) {
        return ToolFamily.Gnu
    }
    throw CcException("`${candidate.path}` does not behave like GCC or Clang:\n" +
        "${describeCommand(program, arguments)}\n${output.stderr}")
}

/** Flags that select architecture, triple and sysroot. */
func targetFlags(chain: Toolchain, candidate: CompilerCandidate, family: ToolFamily): Array<String> {
    let target = chain.target
    let result = ArrayList<String>()
    if (family == ToolFamily.Clang) {
        // Wrappers such as `aarch64-linux-android21-clang` already select the target.
        let prefixed = candidate.path.fileName.startsWith(chain.clangTriple())
        if (!prefixed && (chain.isCross || target.isApple)) {
            result.add("--target=${chain.clangTriple()}")
        }
    } else if (target.isApple) {
        result.add(all: ["-arch", chain.appleArch()])
        let option = if (target.os == "ios") {
            "-miphoneos-version-min"
        } else {
            "-mmacosx-version-min"
        }
        result.add("${option}=${chain.appleDeploymentTarget()}")
    } else if (target.arch == "x86_64") {
        result.add(if (target.pointerWidth == 32) { "-mx32" } else { "-m64" })
    } else if (target.arch == "x86") {
        result.add("-m32")
    }
    match (target.os) {
        case "macos" | "ios" =>
            if (let Some(sdk) <- chain.appleSysroot()) {
                result.add(all: ["-isysroot", sdk.toString()])
            }
        case "ohos" =>
            if (let Some(native) <- chain.ohosNative()) {
                result.add("--sysroot=${native.join("sysroot")}")
            }
            result.add("-D__MUSL__")
        case "wasi" =>
            if (let Some(sysroot) <- chain.wasiSysroot()) {
                result.add("--sysroot=${sysroot}")
            }
        case _ => ()
    }
    result.toArray()
}
