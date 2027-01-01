package autocfg

import build_env.*
import cc.{Build, Tool}
import std.collection.ArrayList
import std.convert.*
import std.fs.*

public enum Compiler {
    | Cjc
    | Cc
}

/** Compile probes without linking or executing target code. */
public class AutoCfg {
    private let env: BuildEnv
    private let directives: Directives
    private let shortCfg: Bool
    private let compiler: Compiler
    private let triple: ?String

    /** `target` defaults to `CJPM_TARGET`, then `TARGET`. */
    public init(compiler!: Compiler = Compiler.Cjc, env!: BuildEnv = BuildEnv.current,
        directives!: Directives = Directives.stdout, shortCfg!: Bool = false,
        target!: ?String = None) {
        this.compiler = compiler
        this.env = env
        this.directives = directives
        this.shortCfg = shortCfg
        triple = target
    }

    /** First line of the selected compiler's --version output. */
    public func version(): String {
        withScratch {dir =>
            let program = match (compiler) {
                case Cjc => cjcProgram()
                case Cc => cTool(dir).path.toString()
            }
            let output = runCommand(program, ["--version"], workingDirectory: dir)
            let text = output.stdout.trimAscii()
            if (!output.success || text.isEmpty()) {
                throw BuildEnvException("cannot read `${program} --version`: ${output.stderr}")
            }
            text.split("\n")[0].trimAscii()
        }
    }

    /** Only emit cfg when the compiler accepts the option on a minimal input. */
    public func probeFlag(flag: String, cfg!: ?String = None): Bool {
        let source = match (compiler) {
            case Cjc => "package probe\npublic func probe(): Int64 { 0 }\n"
            case Cc => "int probe(void) { return 0; }\n"
        }
        probe(source, flags: [flag], cfg: cfg)
    }

    /** `source` is a complete compilation unit, not an expression. */
    public func probe(source: String, flags!: Array<String> = [], cfg!: ?String = None): Bool {
        let supported = withScratch {dir =>
            let (program, base) = match (compiler) {
                case Cjc => (cjcProgram(), ["--target", targetTriple()])
                case Cc => cTool(dir).command([])
            }
            let args = ArrayList<String>(base)
            args.add(all: flags)
            let (input, output) = match (compiler) {
                case Cjc =>
                    args.add(all: ["--output-type", "staticlib"])
                    ("probe.cj", "libprobe.a")
                case Cc =>
                    args.add(all: ["-Werror", "-c"])
                    ("probe.c", "probe.o")
            }
            File.writeTo(dir.join(input), source.toArray())
            args.add(all: [input, "-o", output])
            let result = runCommand(program, args.toArray(), workingDirectory: dir)
            // Some options (e.g. --help) exit successfully without compiling anything.
            result.success && exists(dir.join(output)) && result.stderr.trimAscii().isEmpty()
        }
        if (supported) {
            if (let Some(key) <- cfg) {
                emitCfg(key)
            }
        }
        supported
    }

    /** Prints a cfg directive without probing anything. */
    public func emitCfg(key: String, value!: ?String = None): Unit {
        if (shortCfg) {
            directives.cjCfg(key, value: value)
        } else {
            directives.cjcCfg(key, value: value)
        }
    }

    /** Prints `cfg` if the compiler accepts `flag`; returns whether it does. */
    public func emitFlagCfg(flag: String, cfg: String): Bool {
        probeFlag(flag, cfg: cfg)
    }

    /**
     * Whether the compiler is at least version `minimum`, such as `1.1.0`. Only the numeric
     * part counts, so `1.3.0-alpha` satisfies `1.3.0`.
     */
    public func probeVersion(minimum: String, cfg!: ?String = None): Bool {
        let wanted = numericVersion(minimum) ?? throw IllegalArgumentException("`${minimum}` is not a version")
        let text = version()
        let actual = findVersion(text) ?? throw BuildEnvException("no version number in `${text}`")
        let supported = atLeast(actual, wanted)
        if (supported) {
            if (let Some(key) <- cfg) {
                emitCfg(key)
            }
        }
        supported
    }

    /** Whether cjc can import `path`, such as `std.net.http.*` or `std.fs.Path`. */
    public func probeImport(path: String, cfg!: ?String = None): Bool {
        match (compiler) {
            case Cjc => probe("package probe\nimport ${path}\n", flags: ["-Woff", "all"], cfg: cfg)
            case Cc => probe("#include <${path}>\n", cfg: cfg)
        }
    }

    private func withScratch<T>(body: (Path) -> T): T {
        let dir = Directory.createTemp(env.outDir())
        try {
            body(dir)
        } finally {
            remove(dir, recursive: true)
        }
    }

    private func targetTriple(): String {
        triple ?? env.effectiveTarget()
    }

    private func cjcProgram(): String {
        env.get("CJPM_CJC") ?? env.get("CJC") ?? "cjc"
    }

    private func cTool(dir: Path): Tool {
        // Reuse cc's launchers, target-specific CC/CFLAGS and SDK selection.
        Build(env).outDir(dir).target(targetTriple()).cjpmMetadata(false).getCompiler()
    }
}

/** First word of a `--version` line that starts like a version number. */
func findVersion(text: String): ?Array<Int64> {
    for (word in text.split(" ", removeEmpty: true)) {
        if (word.contains(".")) {
            if (let Some(version) <- numericVersion(word)) {
                return version
            }
        }
    }
    None
}

private func numericVersion(text: String): ?Array<Int64> {
    let numbers = ArrayList<Int64>()
    for (part in text.split("-")[0].split(".")) {
        numbers.add(Int64.tryParse(part) ?? return None)
    }
    numbers.toArray()
}

func atLeast(actual: Array<Int64>, wanted: Array<Int64>): Bool {
    for (i in 0..max(actual.size, wanted.size)) {
        let left = actual.get(i) ?? 0
        let right = wanted.get(i) ?? 0
        if (left != right) {
            return left > right
        }
    }
    true
}
