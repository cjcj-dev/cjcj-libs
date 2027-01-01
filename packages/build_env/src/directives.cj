package build_env

import std.env.*
import std.fs.*
import std.sync.*

/** Library kind accepted by `cjpm::link-lib`. */
public enum LinkKind <: ToString {
    | Static
    | Dylib
    | Framework

    public func toString(): String {
        match (this) {
            case Static => "static"
            case Dylib => "dylib"
            case Framework => "framework"
        }
    }
}

/** Search path kind accepted by `cjpm::link-search`. */
public enum SearchKind <: ToString {
    | Native
    | Dependency
    | FrameworkDir
    | All

    public func toString(): String {
        match (this) {
            case Native => "native"
            case Dependency => "dependency"
            case FrameworkDir => "framework"
            case All => "all"
        }
    }
}

/**
 * Writes `cjpm::*` directives, one per line, to a sink.
 *
 * `Directives.stdout` is what cjpm reads. Other sinks are useful to capture or
 * filter the directives of a nested build step.
 */
public class Directives {
    private static let _stdout = Directives({line: String =>
        let out = getStdOut()
        out.writeln(line)
        out.flush()
    })
    private let sink: (String) -> Unit
    private let lock = Mutex()

    public init(sink: (String) -> Unit) {
        this.sink = sink
    }

    public static prop stdout: Directives {
        get() {
            _stdout
        }
    }

    public func rerunIfChanged(path: String): Unit {
        emit("rerun-if-changed", path)
    }

    public func rerunIfChanged(path: Path): Unit {
        emit("rerun-if-changed", path.toString())
    }

    public func rerunIfEnvChanged(name: String): Unit {
        emit("rerun-if-env-changed", name)
    }

    public func linkLib(name: String, kind!: ?LinkKind = None): Unit {
        match (kind) {
            case Some(k) => emit("link-lib", "${k}=${name}")
            case None => emit("link-lib", name)
        }
    }

    public func linkSearch(path: Path, kind!: ?SearchKind = None): Unit {
        match (kind) {
            case Some(k) => emit("link-search", "${k}=${path}")
            case None => emit("link-search", path.toString())
        }
    }

    public func linkSearch(path: String, kind!: ?SearchKind = None): Unit {
        linkSearch(Path(path), kind: kind)
    }

    public func linkArg(flag: String): Unit {
        emit("link-arg", flag)
    }

    public func cjcArg(flag: String): Unit {
        emit("cjc-arg", flag)
    }

    /** Short spelling for consumers that expect cj-cfg instead of cjpm's cjc-cfg. */
    public func cjCfg(key: String, value!: ?String = None): Unit {
        checkKey("cj-cfg", key)
        match (value) {
            case Some(v) => emit("cj-cfg", "${key}=${v}")
            case None => emit("cj-cfg", key)
        }
    }

    public func cjcCfg(key: String, value!: ?String = None): Unit {
        checkKey("cjc-cfg", key)
        match (value) {
            case Some(v) => emit("cjc-cfg", "${key}=${v}")
            case None => emit("cjc-cfg", key)
        }
    }

    public func cjcEnv(name: String, value: String): Unit {
        checkKey("cjc-env", name)
        emit("cjc-env", "${name}=${value}")
    }

    /** Requires `[package] links` in the manifest of the emitting package. */
    public func metadata(key: String, value: String): Unit {
        checkKey("metadata", key)
        emit("metadata", "${key}=${value}")
    }

    /** Multi-line messages become one directive per line. */
    public func warning(message: String): Unit {
        emitLines("warning", message)
    }

    /** Reports an error; cjpm prints it and aborts the build. */
    public func error(message: String): Unit {
        emitLines("error", message)
    }

    private func emitLines(name: String, message: String): Unit {
        for (line in message.replace("\r\n", "\n").replace("\r", "\n").split("\n")) {
            if (!line.isEmpty()) {
                emit(name, line)
            }
        }
    }

    private func emit(name: String, value: String): Unit {
        if (value.isEmpty()) {
            throw IllegalArgumentException("`cjpm::${name}` needs a value")
        }
        if (value.contains("\n") || value.contains("\r")) {
            throw IllegalArgumentException("the value of `cjpm::${name}` must be a single line")
        }
        synchronized(lock) {
            sink("cjpm::${name}=${value}")
        }
    }

    private static func checkKey(name: String, key: String): Unit {
        if (key.isEmpty() || key.contains("=")) {
            throw IllegalArgumentException("`cjpm::${name}` needs a key without `=`, got `${key}`")
        }
    }
}

public func rerunIfChanged(path: String): Unit {
    Directives.stdout.rerunIfChanged(path)
}

public func rerunIfChanged(path: Path): Unit {
    Directives.stdout.rerunIfChanged(path)
}

public func rerunIfEnvChanged(name: String): Unit {
    Directives.stdout.rerunIfEnvChanged(name)
}

public func linkLib(name: String, kind!: ?LinkKind = None): Unit {
    Directives.stdout.linkLib(name, kind: kind)
}

public func linkSearch(path: Path, kind!: ?SearchKind = None): Unit {
    Directives.stdout.linkSearch(path, kind: kind)
}

public func linkSearch(path: String, kind!: ?SearchKind = None): Unit {
    Directives.stdout.linkSearch(path, kind: kind)
}

public func linkArg(flag: String): Unit {
    Directives.stdout.linkArg(flag)
}

public func cjcArg(flag: String): Unit {
    Directives.stdout.cjcArg(flag)
}

public func cjcCfg(key: String, value!: ?String = None): Unit {
    Directives.stdout.cjcCfg(key, value: value)
}

public func cjcEnv(name: String, value: String): Unit {
    Directives.stdout.cjcEnv(name, value)
}

public func metadata(key: String, value: String): Unit {
    Directives.stdout.metadata(key, value)
}

public func warning(message: String): Unit {
    Directives.stdout.warning(message)
}

public func error(message: String): Unit {
    Directives.stdout.error(message)
}
