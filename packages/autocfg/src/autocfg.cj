package autocfg

import build_env.*
import cc.{Build, Tool}
import std.collection.ArrayList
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

    public init(compiler!: Compiler = Compiler.Cjc, env!: BuildEnv = BuildEnv.current,
        directives!: Directives = Directives.stdout, shortCfg!: Bool = false) {
        this.compiler = compiler
        this.env = env
        this.directives = directives
        this.shortCfg = shortCfg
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
                if (shortCfg) {
                    directives.cjCfg(key)
                } else {
                    directives.cjcCfg(key)
                }
            }
        }
        supported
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
        env.get("CJPM_TARGET") ?? env.target()
    }

    private func cjcProgram(): String {
        env.get("CJPM_CJC") ?? env.get("CJC") ?? "cjc"
    }

    private func cTool(dir: Path): Tool {
        // Reuse cc's launchers, target-specific CC/CFLAGS and SDK selection.
        Build(env).outDir(dir).target(targetTriple()).cjpmMetadata(false).getCompiler()
    }
}
