package cc

import std.collection.*
import std.fs.*

/** Compiling or archiving failed, or no usable toolchain was found. */
public class CcException <: Exception {
    public init(message: String) {
        super(message)
    }

    protected override func getClassName(): String {
        "CcException"
    }
}

/** Outcome of `Build.tryCompile`. */
public enum CompileResult {
    /** Path of the static library. */
    | Compiled(Path)
    | Failed(CcException)
}

public enum ToolFamily <: ToString & Equatable<ToolFamily> {
    | Gnu
    | Clang

    public func toString(): String {
        match (this) {
            case Gnu => "gnu"
            case Clang => "clang"
        }
    }

    public operator func ==(other: ToolFamily): Bool {
        match ((this, other)) {
            case (Gnu, Gnu) | (Clang, Clang) => true
            case _ => false
        }
    }

    public operator func !=(other: ToolFamily): Bool {
        !(this == other)
    }
}

/** A located compiler together with the flags it needs. */
public class Tool {
    public let path: Path
    /** Launcher such as `ccache`, when one is configured. */
    public let wrapper: ?Path
    public let family: ToolFamily
    /** Arguments given with the compiler command, and flags that select triple, sysroot and architecture. */
    public let targetArgs: Array<String>
    /** Every flag, `targetArgs` included, in command line order. */
    public let args: Array<String>

    init(path: Path, wrapper: ?Path, family: ToolFamily, targetArgs: Array<String>, args: Array<String>) {
        this.path = path
        this.wrapper = wrapper
        this.family = family
        this.targetArgs = targetArgs
        this.args = args
    }

    /** Program and arguments that run this tool with `extra` appended. */
    public func command(extra: Array<String>): (String, Array<String>) {
        invocation(path, wrapper, [args, extra])
    }
}

func invocation(path: Path, wrapper: ?Path, groups: Array<Array<String>>): (String, Array<String>) {
    let all = ArrayList<String>()
    if (wrapper.isSome()) {
        all.add(path.toString())
    }
    for (group in groups) {
        all.add(all: group)
    }
    ((wrapper ?? path).toString(), all.toArray())
}
