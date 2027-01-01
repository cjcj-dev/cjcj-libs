package ninja

import build_env.*
import std.collection.*
import std.fs.Path
import std.process.ProcessException

public enum Tool {
    | Ninja
    | Make
    | NMake
}

public class BuildException <: Exception {
    public init(message: String) {
        super(message)
    }

    protected override func getClassName(): String {
        "BuildException"
    }
}

/** Run an existing build file. Arguments and targets never pass through a shell. */
public class Runner {
    private let context: BuildEnv
    private let tool: Tool
    private let extraArgs = ArrayList<String>()
    private let targets = ArrayList<String>()
    private let variables = HashMap<String, String>()
    private var executable: ?String = None
    private var directory: ?Path = None
    private var parallelism: ?Int64 = None
    private var file: ?String = None
    private var ignoreErrors = false
    private var printOnly = false

    public init(tool!: Tool = Tool.Ninja, env!: BuildEnv = BuildEnv.current) {
        this.tool = tool
        context = env
    }

    public func program(path: String): Runner {
        executable = path
        this
    }

    public func dir(path: String): Runner {
        directory = Path(path)
        this
    }

    public func dir(path: Path): Runner {
        directory = path
        this
    }

    /** Build file to use instead of the tool's default; a relative path starts at `dir`. */
    public func buildFile(path: String): Runner {
        if (path.isEmpty()) {
            throw IllegalArgumentException("the build file must not be empty")
        }
        file = path
        this
    }

    /** Keep building targets that do not depend on a failed one. */
    public func keepGoing(enabled: Bool): Runner {
        ignoreErrors = enabled
        this
    }

    /** Let the tool print its commands without running them. */
    public func dryRun(enabled: Bool): Runner {
        printOnly = enabled
        this
    }

    public func jobs(count: Int64): Runner {
        if (count <= 0) {
            throw IllegalArgumentException("job count must be positive")
        }
        parallelism = count
        this
    }

    public func arg(value: String): Runner {
        extraArgs.add(value)
        this
    }

    public func args(values: Array<String>): Runner {
        extraArgs.add(all: values)
        this
    }

    public func target(name: String): Runner {
        if (name.isEmpty() || name.startsWith("-") || name.contains("\0")) {
            throw IllegalArgumentException("expected a build target, got `${name}`")
        }
        targets.add(name)
        this
    }

    public func env(name: String, value: String): Runner {
        variables[name] = value
        this
    }

    /** The program and arguments `run` would use. */
    public func command(): (String, Array<String>) {
        let program = executable ?? match (tool) {
            case Ninja => context.get("NINJA") ?? "ninja"
            case Make => context.get("MAKE") ?? "make"
            case NMake => context.get("NMAKE") ?? "nmake"
        }
        let arguments = ArrayList<String>()
        match (tool) {
            case Ninja | Make =>
                let jobs = parallelism ?? if (context.get("NUM_JOBS").isSome()) { context.numJobs() } else { 1 }
                arguments.add("-j${jobs}")
            case NMake => () // nmake has no -j option.
        }
        let (fileFlag, keepGoingFlags, dryRunFlag) = match (tool) {
            case Ninja => ("-f", ["-k", "0"], "-n")
            case Make => ("-f", ["-k"], "-n")
            case NMake => ("/F", ["/K"], "/N")
        }
        if (let Some(path) <- file) {
            arguments.add(all: [fileFlag, path])
        }
        if (ignoreErrors) {
            arguments.add(all: keepGoingFlags)
        }
        if (printOnly) {
            arguments.add(dryRunFlag)
        }
        arguments.add(all: extraArgs)
        arguments.add(all: targets)
        (program, arguments.toArray())
    }

    /** Capture both streams so tool output cannot accidentally become a cjpm directive. */
    public func run(): CommandOutput {
        let (command, argv) = this.command()
        let base = context.get("CJPM_MANIFEST_DIR")
        let cwd = match (directory) {
            case Some(path) where !path.isAbsolute() && base.isSome() => Path(base.getOrThrow()).join(path)
            case Some(path) => Some(path)
            case None => base.map {p => Path(p)}
        }
        let output = try {
            runCommand(command, argv, workingDirectory: cwd, environment: variables)
        } catch (e: ProcessException) {
            throw BuildException("cannot start `${describeCommand(command, argv)}`: ${e.message}")
        }
        if (!output.success) {
            let place = match (cwd) {
                case Some(path) => " in `${path}`"
                case None => ""
            }
            throw BuildException("`${describeCommand(command, argv)}`${place} exited with ${output.exitCode}:\n" +
                output.stdout + output.stderr)
        }
        output
    }
}
