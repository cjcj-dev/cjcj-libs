package target_lexicon

public enum Arch <: ToString & Equatable<Arch> {
    | X86_64
    | Aarch64
    | Arm64
    | Arm
    | ArmEB
    | X86
    | Riscv32
    | Riscv64
    | Wasm32
    | Wasm64
    | Powerpc
    | Powerpc64
    | Powerpc64le
    | S390x
    | LoongArch64
    | Mips
    | Mipsel
    | Mips64
    | Mips64el
    | Sparc
    | Sparc64
    | Bpfel
    | Bpfeb

    public func toString(): String {
        match (this) {
            case X86_64 => "x86_64"
            case Aarch64 => "aarch64"
            case Arm64 => "arm64"
            case Arm => "arm"
            case ArmEB => "armeb"
            case X86 => "x86"
            case Riscv32 => "riscv32"
            case Riscv64 => "riscv64"
            case Wasm32 => "wasm32"
            case Wasm64 => "wasm64"
            case Powerpc => "powerpc"
            case Powerpc64 => "powerpc64"
            case Powerpc64le => "powerpc64le"
            case S390x => "s390x"
            case LoongArch64 => "loongarch64"
            case Mips => "mips"
            case Mipsel => "mipsel"
            case Mips64 => "mips64"
            case Mips64el => "mips64el"
            case Sparc => "sparc"
            case Sparc64 => "sparc64"
            case Bpfel => "bpfel"
            case Bpfeb => "bpfeb"
        }
    }

    public operator func ==(other: Arch): Bool {
        toString() == other.toString()
    }

    internal static func lookup(name: String): ?Arch {
        for (value in [Arch.X86_64, Arch.Aarch64, Arch.Arm64, Arch.Arm, Arch.ArmEB, Arch.X86, Arch.Riscv32,
            Arch.Riscv64, Arch.Wasm32, Arch.Wasm64, Arch.Powerpc, Arch.Powerpc64, Arch.Powerpc64le, Arch.S390x,
            Arch.LoongArch64, Arch.Mips, Arch.Mipsel, Arch.Mips64, Arch.Mips64el, Arch.Sparc, Arch.Sparc64, Arch.Bpfel,
            Arch.Bpfeb]) {
            if (value.toString() == name) {
                return value
            }
        }
        return None
    }
}

public enum Vendor <: ToString & Equatable<Vendor> {
    | Unknown | Apple | Pc | W64 | Ibm | Nvidia | Fortanix | Sun | Uwp | Esp | Espressif

    public func toString(): String {
        match (this) {
            case Unknown => "unknown"
            case Apple => "apple"
            case Pc => "pc"
            case W64 => "w64"
            case Ibm => "ibm"
            case Nvidia => "nvidia"
            case Fortanix => "fortanix"
            case Sun => "sun"
            case Uwp => "uwp"
            case Esp => "esp"
            case Espressif => "espressif"
        }
    }

    public operator func ==(other: Vendor): Bool {
        toString() == other.toString()
    }

    internal static func lookup(name: String): ?Vendor {
        for (value in [Vendor.Unknown, Vendor.Apple, Vendor.Pc, Vendor.W64, Vendor.Ibm, Vendor.Nvidia, Vendor.Fortanix,
            Vendor.Sun, Vendor.Uwp, Vendor.Esp, Vendor.Espressif]) {
            if (value.toString() == name) {
                return value
            }
        }
        return None
    }
}

public enum OperatingSystem <: ToString & Equatable<OperatingSystem> {
    | Unknown
    | Linux
    | Darwin
    | Ios
    | TvOs
    | WatchOs
    | VisionOs
    | Windows
    | FreeBsd
    | NetBsd
    | OpenBsd
    | Dragonfly
    | Solaris
    | Aix
    | Haiku
    | Fuchsia
    | Redox
    | Emscripten
    | Wasi
    | Wasip2
    | Wasip3
    | Js
    | Bare
    | Uefi

    public func toString(): String {
        match (this) {
            case Unknown => "unknown"
            case Linux => "linux"
            case Darwin => "darwin"
            case Ios => "ios"
            case TvOs => "tvos"
            case WatchOs => "watchos"
            case VisionOs => "visionos"
            case Windows => "windows"
            case FreeBsd => "freebsd"
            case NetBsd => "netbsd"
            case OpenBsd => "openbsd"
            case Dragonfly => "dragonfly"
            case Solaris => "solaris"
            case Aix => "aix"
            case Haiku => "haiku"
            case Fuchsia => "fuchsia"
            case Redox => "redox"
            case Emscripten => "emscripten"
            case Wasi => "wasi"
            case Wasip2 => "wasip2"
            case Wasip3 => "wasip3"
            case Js => "js"
            case Bare => "none"
            case Uefi => "uefi"
        }
    }

    public operator func ==(other: OperatingSystem): Bool {
        toString() == other.toString()
    }

    internal static func lookup(name: String): ?OperatingSystem {
        for (value in [OperatingSystem.Unknown, OperatingSystem.Linux, OperatingSystem.Darwin, OperatingSystem.Ios,
            OperatingSystem.TvOs, OperatingSystem.WatchOs, OperatingSystem.VisionOs, OperatingSystem.Windows,
            OperatingSystem.FreeBsd, OperatingSystem.NetBsd, OperatingSystem.OpenBsd, OperatingSystem.Dragonfly,
            OperatingSystem.Solaris, OperatingSystem.Aix, OperatingSystem.Haiku, OperatingSystem.Fuchsia,
            OperatingSystem.Redox, OperatingSystem.Emscripten, OperatingSystem.Wasi, OperatingSystem.Wasip2,
            OperatingSystem.Wasip3, OperatingSystem.Js, OperatingSystem.Bare, OperatingSystem.Uefi]) {
            if (value.toString() == name) {
                return value
            }
        }
        return None
    }
}

public enum Environment <: ToString & Equatable<Environment> {
    | Unknown
    | Gnu
    | GnuEabi
    | GnuEabihf
    | GnuX32
    | GnuIlp32
    | GnuAbi64
    | Musl
    | MuslEabi
    | MuslEabihf
    | Uclibc
    | UclibcEabi
    | UclibcEabihf
    | Newlib
    | Android
    | Ohos
    | Msvc
    | Mingw
    | Sim
    | Macabi
    | Eabi
    | Eabihf
    | Sgx
    | Softfloat

    public func toString(): String {
        match (this) {
            case Unknown => "unknown"
            case Gnu => "gnu"
            case GnuEabi => "gnueabi"
            case GnuEabihf => "gnueabihf"
            case GnuX32 => "gnux32"
            case GnuIlp32 => "gnuilp32"
            case GnuAbi64 => "gnuabi64"
            case Musl => "musl"
            case MuslEabi => "musleabi"
            case MuslEabihf => "musleabihf"
            case Uclibc => "uclibc"
            case UclibcEabi => "uclibceabi"
            case UclibcEabihf => "uclibceabihf"
            case Newlib => "newlib"
            case Android => "android"
            case Ohos => "ohos"
            case Msvc => "msvc"
            case Mingw => "mingw"
            case Sim => "simulator"
            case Macabi => "macabi"
            case Eabi => "eabi"
            case Eabihf => "eabihf"
            case Sgx => "sgx"
            case Softfloat => "softfloat"
        }
    }

    public operator func ==(other: Environment): Bool {
        toString() == other.toString()
    }

    internal static func lookup(name: String): ?Environment {
        for (value in [Environment.Unknown, Environment.Gnu, Environment.GnuEabi, Environment.GnuEabihf,
            Environment.GnuX32, Environment.GnuIlp32, Environment.GnuAbi64, Environment.Musl, Environment.MuslEabi,
            Environment.MuslEabihf, Environment.Uclibc, Environment.UclibcEabi, Environment.UclibcEabihf,
            Environment.Newlib, Environment.Android, Environment.Ohos, Environment.Msvc, Environment.Mingw,
            Environment.Sim, Environment.Macabi, Environment.Eabi, Environment.Eabihf, Environment.Sgx,
            Environment.Softfloat]) {
            if (value.toString() == name) {
                return value
            }
        }
        return None
    }
}

public enum BinaryFormat <: ToString & Equatable<BinaryFormat> {
    | Unknown | Elf | Coff | MachO | Wasm | Xcoff

    public func toString(): String {
        match (this) {
            case Unknown => "unknown"
            case Elf => "elf"
            case Coff => "coff"
            case MachO => "macho"
            case Wasm => "wasm"
            case Xcoff => "xcoff"
        }
    }

    public operator func ==(other: BinaryFormat): Bool {
        toString() == other.toString()
    }

    internal static func lookup(name: String): ?BinaryFormat {
        for (value in [BinaryFormat.Unknown, BinaryFormat.Elf, BinaryFormat.Coff, BinaryFormat.MachO, BinaryFormat.Wasm,
            BinaryFormat.Xcoff]) {
            if (value.toString() == name) {
                return value
            }
        }
        return None
    }
}

public enum Endianness <: ToString & Equatable<Endianness> {
    | Little
    | Big

    public func toString(): String {
        match (this) {
            case Little => "little"
            case Big => "big"
        }
    }

    public operator func ==(other: Endianness): Bool {
        toString() == other.toString()
    }
}
