package build_env

import std.fs.*

public func outDir(): Path {
    BuildEnv.current.outDir()
}

public func target(): String {
    BuildEnv.current.target()
}

public func host(): String {
    BuildEnv.current.host()
}

public func numJobs(): Int64 {
    BuildEnv.current.numJobs()
}

public func optLevel(): String {
    BuildEnv.current.optLevel()
}

public func isDebug(): Bool {
    BuildEnv.current.isDebug()
}

public func profile(): String {
    BuildEnv.current.profile()
}

public func manifestDir(): Path {
    BuildEnv.current.manifestDir()
}

public func manifestLinks(): ?String {
    BuildEnv.current.manifestLinks()
}

public func pkgName(): String {
    BuildEnv.current.pkgName()
}

public func pkgVersion(): String {
    BuildEnv.current.pkgVersion()
}

public func cjcPath(): Path {
    BuildEnv.current.cjcPath()
}

public func arPath(): ?Path {
    BuildEnv.current.arPath()
}

public func sdkRoot(): Path {
    BuildEnv.current.sdkRoot()
}

public func targetOs(): String {
    BuildEnv.current.targetOs()
}

public func targetArch(): String {
    BuildEnv.current.targetArch()
}

public func targetEnv(): String {
    BuildEnv.current.targetEnv()
}

public func targetFamily(): String {
    BuildEnv.current.targetFamily()
}

public func targetPointerWidth(): Int64 {
    BuildEnv.current.targetPointerWidth()
}

public func isUnix(): Bool {
    BuildEnv.current.isUnix()
}

public func isWindows(): Bool {
    BuildEnv.current.isWindows()
}

public func dep(links: String, key: String): ?String {
    BuildEnv.current.dep(links, key)
}

public func cjpmTarget(): ?String {
    BuildEnv.current.cjpmTarget()
}

public func effectiveTarget(): String {
    BuildEnv.current.effectiveTarget()
}

public func cjpmPath(): ?Path {
    BuildEnv.current.cjpmPath()
}

public func targetEndian(): String {
    BuildEnv.current.targetEndian()
}
