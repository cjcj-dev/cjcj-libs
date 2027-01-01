package build_env

import std.collection.*
import std.env.*
import std.fs.*
import std.process.*

/** Exit status and captured output of a finished command. */
public class CommandOutput {
    public let exitCode: Int64
    public let stdout: String
    public let stderr: String

    public init(exitCode: Int64, stdout: String, stderr: String) {
        this.exitCode = exitCode
        this.stdout = stdout
        this.stderr = stderr
    }

    public prop success: Bool {
        get() {
            exitCode == 0
        }
    }
}

/**
 * Runs a command to completion and captures its output.
 *
 * `environment` is added to the inherited environment. Throws `ProcessException`
 * when the program cannot be started.
 */
public func runCommand(
    program: String,
    arguments: Array<String>,
    workingDirectory!: ?Path = None,
    environment!: ?Map<String, String> = None
): CommandOutput {
    let childEnv: ?Map<String, String> = match (environment) {
        case Some(extra) where !extra.isEmpty() =>
            let merged = HashMap<String, String>()
            for ((k, v) in getVariables()) {
                merged[k] = v
            }
            for ((k, v) in extra) {
                merged[k] = v
            }
            Some(merged)
        case _ => None
    }
    let (code, out, err) = executeWithOutput(program, arguments, workingDirectory: workingDirectory,
        environment: childEnv, stdIn: ProcessRedirect.Discard)
    CommandOutput(code, decode(out), decode(err))
}

/** Renders a command for diagnostics, quoting arguments that contain spaces or quotes. */
public func describeCommand(program: String, arguments: Array<String>): String {
    let parts = ArrayList<String>()
    parts.add(quoteArgument(program))
    for (argument in arguments) {
        parts.add(quoteArgument(argument))
    }
    String.join(parts.toArray(), delimiter: " ")
}

private func quoteArgument(text: String): String {
    if (text.isEmpty() || text.contains(" ") || text.contains("\"")) {
        "\"" + text.replace("\\", "\\\\").replace("\"", "\\\"") + "\""
    } else {
        text
    }
}

/**
 * Finds an executable. Names without a separator are searched in `searchPath`
 * (default: the `PATH` variable); other names are checked as they are.
 */
public func findExecutable(name: String, searchPath!: ?String = None): ?Path {
    if (name.isEmpty()) {
        return None
    }
    if (name.contains("/") || name.contains("\\")) {
        return firstExecutable(name)
    }
    let path = searchPath ?? (getVariable("PATH") ?? "")
    for (dir in path.split(Path.ListSeparator)) {
        if (dir.isEmpty()) {
            continue
        }
        if (let Some(found) <- firstExecutable(Path(dir).join(name).toString())) {
            return found
        }
    }
    None
}

private func firstExecutable(base: String): ?Path {
    for (suffix in executableSuffixes()) {
        let candidate = base + suffix
        if (isExecutableFile(candidate)) {
            return Path(candidate)
        }
    }
    None
}

@When[os == "Windows"]
private func executableSuffixes(): Array<String> {
    [".exe", ".cmd", ".bat", ""]
}

@When[os != "Windows"]
private func executableSuffixes(): Array<String> {
    [""]
}

private func isExecutableFile(path: String): Bool {
    try {
        if (!exists(path)) {
            return false
        }
        let info = FileInfo(canonicalize(path))
        !info.isDirectory() && info.canExecute()
    } catch (_: Exception) {
        false
    }
}

private func decode(bytes: Array<Byte>): String {
    try {
        String.fromUtf8(bytes)
    } catch (_: Exception) {
        // Tools may print in a legacy code page; keep the ASCII part readable.
        String.fromUtf8(Array<Byte>(bytes.size, {i: Int64 => if (bytes[i] < 128) { bytes[i] } else { b'?' }}))
    }
}
