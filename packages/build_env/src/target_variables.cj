package build_env

import std.collection.*

/**
 * Reads tool variables such as `CC` or `PKG_CONFIG_PATH` with target-specific overrides.
 *
 * `targeted("CC")` looks up `CC_<target>`, `CC_<target with underscores>`, then `HOST_CC`
 * for native or `TARGET_CC` for cross builds, and finally `CC`.
 */
public class TargetVariables {
    public let target: TargetInfo
    public let host: TargetInfo
    private let env: BuildEnv
    private let names = ArrayList<String>()

    public init(env: BuildEnv, target: String, host: String) {
        this.env = env
        this.target = TargetInfo(target)
        this.host = TargetInfo(host)
    }

    public prop isCross: Bool {
        get() {
            target.arch != host.arch || target.os != host.os || target.env != host.env
        }
    }

    /** Names of the variables read so far, for `rerun-if-env-changed`. */
    public prop consulted: Array<String> {
        get() {
            names.toArray()
        }
    }

    /** Non-empty value of exactly `name`. */
    public func exact(name: String): ?String {
        if (!names.contains(name)) {
            names.add(name)
        }
        match (env.get(name)) {
            case Some(v) where !v.isEmpty() => v
            case _ => None
        }
    }

    public func targeted(name: String): ?String {
        let kind = if (isCross) {
            "TARGET"
        } else {
            "HOST"
        }
        let triple = target.triple
        for (candidate in ["${name}_${triple}", "${name}_${triple.replace("-", "_")}", "${kind}_${name}", name]) {
            if (let Some(v) <- exact(candidate)) {
                return v
            }
        }
        None
    }
}
