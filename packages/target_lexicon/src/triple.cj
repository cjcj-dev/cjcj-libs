package target_lexicon

private func architecture(s: String): ?Arch {
    match (s) {
        case "amd64" => Arch.X86_64
        case "i386" | "i486" | "i586" | "i686" => Arch.X86
        case "armv5te" | "armv6" | "armv7" | "armv7a" | "armv7s" | "thumbv6m" | "thumbv7m" | "thumbv7em" | "thumbv7neon"
            | "thumbv8m.base" | "thumbv8m.main" => Arch.Arm
        case "riscv64gc" | "riscv64imac" => Arch.Riscv64
        case "riscv32i" | "riscv32im" | "riscv32imc" | "riscv32imac" => Arch.Riscv32
        case "x86_64h" => Arch.X86_64
        case "arm64e" => Arch.Arm64
        case _ => Arch.lookup(s)
    }
}

private func hasVersion(s: String, prefix: String): Bool {
    if (!s.startsWith(prefix)) {
        return false
    }
    if (s == prefix) {
        return true
    }
    for (part in s[prefix.size..].split(".")) {
        if (part.isEmpty()) {
            return false
        }
        for (c in part.toRuneArray()) {
            if (c < r'0' || c > r'9') {
                return false
            }
        }
    }
    return true
}

private func system(s: String): ?OperatingSystem {
    match (s) {
        case "mingw32" | "win32" => OperatingSystem.Windows
        case "wasip1" => OperatingSystem.Wasi
        case "ohos" | "android" => OperatingSystem.Linux
        case _ =>
            if (hasVersion(s, "macosx") || hasVersion(s, "macos")) {
                return OperatingSystem.Darwin
            }
            for (os in [OperatingSystem.Darwin, OperatingSystem.Ios, OperatingSystem.TvOs, OperatingSystem.WatchOs,
                OperatingSystem.VisionOs, OperatingSystem.FreeBsd]) {
                if (hasVersion(s, os.toString())) {
                    return os
                }
            }
            OperatingSystem.lookup(s)
    }
}

private func abi(s: String): ?Environment {
    if (s == "sim") {
        return Environment.Sim
    }
    if (hasVersion(s, "android") || hasVersion(s, "androideabi")) {
        return Environment.Android
    }
    return Environment.lookup(s)
}

private func darwin(os: OperatingSystem): Bool {
    match (os) {
        case Darwin | Ios | TvOs | WatchOs | VisionOs => true
        case _ => false
    }
}

private func inferFormat(arch: Arch, os: OperatingSystem): BinaryFormat {
    if (arch == Arch.Wasm32 || arch == Arch.Wasm64) {
        return BinaryFormat.Wasm
    }
    if (darwin(os)) {
        return BinaryFormat.MachO
    }
    match (os) {
        case Windows | Uefi => BinaryFormat.Coff
        case Aix => BinaryFormat.Xcoff
        case Unknown => BinaryFormat.Unknown
        case _ => BinaryFormat.Elf
    }
}

// Preserve the source spelling (including sub-architectures, omitted vendors
// and deployment versions) separately from the normalized components.
public struct Triple <: ToString {
    public let arch: Arch
    public let vendor: Vendor
    public let os: OperatingSystem
    public let environment: Environment
    public let binaryFormat: BinaryFormat
    private let spelling: String

    private init(text: String, arch: Arch, vendor: Vendor, os: OperatingSystem, env: Environment, fmt: BinaryFormat) {
        this.spelling = text
        this.arch = arch
        this.vendor = vendor
        this.os = os
        this.environment = env
        this.binaryFormat = fmt
    }

    public static func parse(text: String): ?Triple {
        let parts = text.split("-")
        if (parts.size < 2 || parts.size > 5) {
            return None
        }
        for (part in parts) {
            if (part.isEmpty()) {
                return None
            }
        }
        let arch = architecture(parts[0]) ?? return None
        var index = 1
        var vendor = Vendor.Unknown
        if (parts.size >= 3) {
            if (let Some(v) <- Vendor.lookup(parts[index])) {
                vendor = v
                index++
            }
        }
        let token = parts[index]
        let os = system(token) ?? return None
        index++
        var env = match (token) {
            case "mingw32" => Environment.Mingw
            case "ohos" => Environment.Ohos
            case "android" => Environment.Android
            case _ => Environment.Unknown
        }
        if (index < parts.size && env == Environment.Unknown) {
            if (let Some(e) <- abi(parts[index])) {
                env = e
                index++
            }
        }
        var fmt = inferFormat(arch, os)
        if (index < parts.size) {
            fmt = BinaryFormat.lookup(parts[index]) ?? return None
            index++
        }
        if (index != parts.size) {
            return None
        }
        return Triple(text, arch, vendor, os, env, fmt)
    }

    public func toString(): String {
        spelling
    }

    public func pointerWidth(): Int64 {
        if (environment == Environment.GnuX32 || environment == Environment.GnuIlp32) {
            return 32
        }
        match (arch) {
            case X86 | Arm | ArmEB | Riscv32 | Wasm32 | Powerpc | Mips | Mipsel | Sparc => 32
            case _ => 64
        }
    }

    public func isWasm(): Bool {
        arch == Arch.Wasm32 || arch == Arch.Wasm64
    }
    public func isWindows(): Bool {
        os == OperatingSystem.Windows
    }
    public func isDarwin(): Bool {
        darwin(os)
    }

    public func isUnix(): Bool {
        if (isWasm()) {
            return false
        }
        match (os) {
            case Linux | FreeBsd | NetBsd | OpenBsd | Dragonfly | Solaris | Aix | Haiku | Fuchsia | Redox => true
            case _ => isDarwin()
        }
    }

    public func exeSuffix(): String {
        if (isWindows()) {
            return ".exe"
        }
        if (os == OperatingSystem.Uefi) {
            return ".efi"
        }
        if (isWasm()) {
            return ".wasm"
        }
        return ""
    }

    public func dylibPrefix(): String {
        if (isWindows() || isWasm()) {
            ""
        } else {
            "lib"
        }
    }

    public func dylibSuffix(): String {
        if (isWindows()) {
            return ".dll"
        }
        if (isDarwin()) {
            return ".dylib"
        }
        if (isWasm()) {
            return ".wasm"
        }
        return ".so"
    }

    public func staticlibSuffix(): String {
        if (isWindows() && environment == Environment.Msvc) {
            ".lib"
        } else {
            ".a"
        }
    }

    // Mirrors the cjnative SDK layout under modules/, lib/ and runtime/lib/.
    public func cangjieTargetDir(): String {
        if (isWasm()) {
            let platform = if (os == OperatingSystem.Unknown) {
                "js"
            } else {
                os.toString()
            }
            return "${arch}_${platform}_cjnative"
        }
        var platform = os.toString()
        match (environment) {
            case Unknown | Gnu | Mingw => ()
            case Android =>
                platform += "_android"
                if (arch == Arch.Arm) {
                    for (part in spelling.split("-")) {
                        if (part.startsWith("androideabi")) {
                            platform += part["androideabi".size..]
                        } else if (part.startsWith("android")) {
                            platform += part["android".size..]
                        }
                    }
                }
            case _ => platform += "_${environment}"
        }
        return "${platform}_${arch}_cjnative"
    }
}

public func parse(text: String): ?Triple {
    Triple.parse(text)
}
