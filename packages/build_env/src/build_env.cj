package build_env

import std.collection.*
import std.convert.*
import std.env.*
import std.fs.*

/** A build-script variable is missing or malformed. */
public class BuildEnvException <: Exception {
    public init(message: String) {
        super(message)
    }

    protected override func getClassName(): String {
        "BuildEnvException"
    }
}

/**
 * Typed view over the variables cjpm passes to `build.cj`.
 *
 * `BuildEnv.current` reads the process environment. A custom lookup can be
 * supplied to run build logic against a synthetic environment.
 */
public class BuildEnv {
    private static let _current = BuildEnv({name: String => getVariable(name)})
    private let lookup: (String) -> ?String

    public init(lookup: (String) -> ?String) {
        this.lookup = lookup
    }

    public init(variables: Map<String, String>) {
        this.lookup = {name: String => variables.get(name)}
    }

    public static prop current: BuildEnv {
        get() {
            _current
        }
    }

    /** Raw lookup; `None` when the variable is not set. */
    public func get(name: String): ?String {
        lookup(name)
    }

    /** Raw lookup that throws `BuildEnvException` when the variable is not set. */
    public func require(name: String): String {
        match (lookup(name)) {
            case Some(v) => v
            case None => throw BuildEnvException(
                "environment variable `${name}` is not set; is this program running as a cjpm build script?")
        }
    }

    public func outDir(): Path {
        Path(require("OUT_DIR"))
    }

    public func target(): String {
        require("TARGET")
    }

    /** Target that `cjpm build --target` names, when the variable is present. */
    public func cjpmTarget(): ?String {
        nonEmpty("CJPM_TARGET")
    }

    /** `CJPM_TARGET` if it is set, otherwise `TARGET`. */
    public func effectiveTarget(): String {
        cjpmTarget() ?? target()
    }

    public func host(): String {
        require("HOST")
    }

    public func numJobs(): Int64 {
        let text = require("NUM_JOBS")
        match (Int64.tryParse(text)) {
            case Some(n) where n > 0 => n
            case _ => throw BuildEnvException("`NUM_JOBS` must be a positive integer, got `${text}`")
        }
    }

    public func optLevel(): String {
        let level = require("OPT_LEVEL")
        match (level) {
            case "0" | "1" | "2" | "3" | "s" | "z" => level
            case _ => throw BuildEnvException("`OPT_LEVEL` must be one of 0, 1, 2, 3, s, z, got `${level}`")
        }
    }

    public func isDebug(): Bool {
        let text = require("DEBUG")
        match (text) {
            case "true" => true
            case "false" => false
            case _ => throw BuildEnvException("`DEBUG` must be `true` or `false`, got `${text}`")
        }
    }

    public func profile(): String {
        require("PROFILE")
    }

    public func manifestDir(): Path {
        Path(require("CJPM_MANIFEST_DIR"))
    }

    /** Value of `[package] links`, if the manifest declares one. */
    public func manifestLinks(): ?String {
        nonEmpty("CJPM_MANIFEST_LINKS")
    }

    public func pkgName(): String {
        require("CJPM_PKG_NAME")
    }

    public func pkgVersion(): String {
        require("CJPM_PKG_VERSION")
    }

    public func cjcPath(): Path {
        Path(nonEmpty("CJPM_CJC") ?? nonEmpty("CJC") ?? require("CJPM_CJC"))
    }

    /** The running cjpm, when `CJPM` is set. */
    public func cjpmPath(): ?Path {
        match (nonEmpty("CJPM")) {
            case Some(v) => Path(v)
            case None => None
        }
    }

    /** Archiver selected by cjpm, if it knows one. */
    public func arPath(): ?Path {
        match (nonEmpty("CJPM_AR")) {
            case Some(v) => Path(v)
            case None => None
        }
    }

    public func sdkRoot(): Path {
        Path(require("CJPM_SDK_ROOT"))
    }

    public func targetOs(): String {
        require("CJPM_CFG_TARGET_OS")
    }

    public func targetArch(): String {
        require("CJPM_CFG_TARGET_ARCH")
    }

    /** ABI or libc of the target; an empty string when the target has none. */
    public func targetEnv(): String {
        lookup("CJPM_CFG_TARGET_ENV") ?? ""
    }

    public func targetFamily(): String {
        require("CJPM_CFG_TARGET_FAMILY")
    }

    /** `little` or `big`; derived from the target triple unless `CJPM_CFG_TARGET_ENDIAN` is set. */
    public func targetEndian(): String {
        nonEmpty("CJPM_CFG_TARGET_ENDIAN") ?? TargetInfo(effectiveTarget()).endian
    }

    public func targetPointerWidth(): Int64 {
        let text = require("CJPM_CFG_TARGET_POINTER_WIDTH")
        match (Int64.tryParse(text)) {
            case Some(n) where n == 32 || n == 64 => n
            case _ => throw BuildEnvException("`CJPM_CFG_TARGET_POINTER_WIDTH` must be 32 or 64, got `${text}`")
        }
    }

    public func isUnix(): Bool {
        lookup("CJPM_CFG_UNIX") == Some("1")
    }

    public func isWindows(): Bool {
        lookup("CJPM_CFG_WINDOWS") == Some("1")
    }

    /** Metadata `key` exported by the direct dependency that declares `links`. */
    public func dep(links: String, key: String): ?String {
        lookup(depVariableName(links, key))
    }

    private func nonEmpty(name: String): ?String {
        match (lookup(name)) {
            case Some(v) where !v.isEmpty() => v
            case _ => None
        }
    }
}

/** Name of the variable that carries `key` from the dependency that declares `links`. */
public func depVariableName(links: String, key: String): String {
    "DEP_${envSegment(links)}_${envSegment(key)}"
}

/** Upper-cases ASCII letters and replaces every other non-alphanumeric character by `_`. */
public func envSegment(text: String): String {
    let out = StringBuilder()
    for (ch in text.runes()) {
        if (ch.isAsciiLetter() || ch.isAsciiNumber()) {
            out.append(ch.toAsciiUpperCase())
        } else {
            out.append(r'_')
        }
    }
    out.toString()
}
