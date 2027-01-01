package ninja

import build_env.*
import std.collection.*
import std.fs.Path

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
    private let args = ArrayList<String>()
    private let targets = ArrayList<String>()
    private let variables = HashMap<String, String>()
    private var executable: ?String = None
    private var directory: ?Path = None
    private var parallelism: ?Int64 = None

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

    public func jobs(count: Int64): Runner {
        if (count <= 0) {
            throw IllegalArgumentException("job count must be positive")
        }
        parallelism = count
        this
    }

    public func arg(value: String): Runner {
        args.add(value)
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

    /** Capture both streams so tool output cannot accidentally become a cjpm directive. */
    public func run(): CommandOutput {
        let command = executable ?? match (tool) {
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
        arguments.add(all: args)
        arguments.add(all: targets)
        let base = context.get("CJPM_MANIFEST_DIR")
        let cwd = match (directory) {
            case Some(path) where !path.isAbsolute() && base.isSome() => Path(base.getOrThrow()).join(path)
            case Some(path) => Some(path)
            case None => base.map {p => Path(p)}
        }
        let argv = arguments.toArray()
        let output = runCommand(command, argv, workingDirectory: cwd, environment: variables)
        if (!output.success) {
            throw BuildException("`${describeCommand(command, argv)}` exited with ${output.exitCode}:\n" +
                output.stdout + output.stderr)
        }
        output
    }
}
