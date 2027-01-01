package build_env

/** Target properties derived from a triple, using the `CJPM_CFG_TARGET_*` vocabulary. */
public struct TargetInfo {
    public let triple: String
    /** `x86_64`, `aarch64`, `x86`, `arm`, `wasm32`, or the raw architecture when unknown. */
    public let arch: String
    /** `linux`, `macos`, `ios`, `windows`, `android`, `ohos`, `wasi` or `none`. */
    public let os: String
    /** `gnu`, `musl`, `msvc`, `mingw`, `sim` or an empty string. */
    public let env: String
    /** ABI spelling before grouping variants such as `gnux32` into the cjpm environment. */
    public let abi: String

    public init(triple: String) {
        let parts = triple.split("-")
        let tail = if (parts.size > 1) {
            parts[1..]
        } else {
            Array<String>()
        }
        let detectedOs = detectOs(tail)
        let (environment, abiName) = detectAbi(tail, detectedOs)
        this.triple = triple
        this.arch = normalizeArch(parts[0])
        this.os = detectedOs
        this.abi = abiName
        this.env = environment
    }

    public prop family: String {
        get() {
            match (os) {
                case "windows" => "windows"
                case "wasi" => "wasm"
                case "none" => if (arch == "wasm32") {
                    "wasm"
                } else {
                    ""
                }
                case _ => "unix"
            }
        }
    }

    public prop pointerWidth: Int64 {
        get() {
            // x32 and ILP32 use 32-bit pointers on a 64-bit architecture.
            if (abi.endsWith("x32") || abi.endsWith("ilp32")) {
                return 32
            }
            match (arch) {
                case "x86" | "arm" | "wasm32" | "powerpc" | "powerpcle" | "sparc" | "m68k" | "loongarch32" => 32
                case _ => if (arch.startsWith("riscv32") || (arch.startsWith("mips") && !arch.contains("64"))) {
                    32
                } else {
                    64
                }
            }
        }
    }

    /** `little` or `big`. */
    public prop endian: String {
        get() {
            let raw = triple.split("-")[0]
            let big = match (raw) {
                case "s390x" | "m68k" | "sparc" | "sparc64" | "sparcv9" | "powerpc" | "powerpc64" | "aarch64_be" => true
                case _ => raw.startsWith("armeb") || raw.startsWith("thumbeb") || raw.startsWith("armv7eb") ||
                    (raw.startsWith("mips") && !raw.contains("el")) || (raw.startsWith("riscv") && raw.endsWith("be"))
            }
            if (big) {
                "big"
            } else {
                "little"
            }
        }
    }

    /** Whether both triples name the same architecture, OS and ABI, ignoring vendor and OS version. */
    public func isEquivalent(other: TargetInfo): Bool {
        arch == other.arch && os == other.os && abi == other.abi &&
            pointerWidth == other.pointerWidth && endian == other.endian
    }

    public prop isApple: Bool {
        get() {
            os == "macos" || os == "ios"
        }
    }

    /** API level or OS version appended to the OS component, such as `31` in `android31`. */
    public prop osVersion: ?String {
        get() {
            for (part in triple.split("-")) {
                for (prefix in ["androideabi", "android", "macosx", "macos", "darwin", "ios"]) {
                    if (part.startsWith(prefix)) {
                        return if (part.size == prefix.size) {
                            None
                        } else {
                            Some(part[prefix.size..])
                        }
                    }
                }
            }
            None
        }
    }
}

private func normalizeArch(raw: String): String {
    match (raw) {
        case "arm64" | "arm64e" | "aarch64" => "aarch64"
        case "amd64" | "x86_64" | "x86_64h" => "x86_64"
        case "i386" | "i486" | "i586" | "i686" | "x86" => "x86"
        case _ => if (raw.startsWith("arm") || raw.startsWith("thumb")) {
            "arm"
        } else {
            raw
        }
    }
}

// `linux` comes last: Android and OpenHarmony triples contain it too.
private let OS_PREFIXES: Array<(String, String)> = [
    ("android", "android"),
    ("ohos", "ohos"),
    ("ios", "ios"),
    ("darwin", "macos"),
    ("macos", "macos"),
    ("mingw", "windows"),
    ("windows", "windows"),
    ("wasi", "wasi"),
    ("linux", "linux")
]

private func detectOs(parts: Array<String>): String {
    for ((prefix, name) in OS_PREFIXES) {
        for (part in parts) {
            if (part.startsWith(prefix)) {
                return name
            }
        }
    }
    "none"
}

private func detectAbi(parts: Array<String>, os: String): (String, String) {
    for (part in parts) {
        if (part.startsWith("msvc")) {
            return ("msvc", "msvc")
        }
        if (part.startsWith("mingw") || (os == "windows" && part.startsWith("gnu"))) {
            return ("mingw", "mingw")
        }
        if (part.startsWith("musl")) {
            return ("musl", part)
        }
        if (part.startsWith("gnu")) {
            return ("gnu", part)
        }
        if (part.startsWith("eabi") || part.endsWith("x32") || part.endsWith("ilp32")) {
            return ("", part)
        }
        if (part == "simulator" || part == "sim") {
            return ("sim", "sim")
        }
    }
    ("", "")
}
