package target_lexicon

// cjc cannot tell musl from glibc here, so both report `gnu`.

@When[arch == "x86_64"]
let HOST_ARCH: String = "x86_64"
@When[arch == "aarch64"]
let HOST_ARCH: String = "aarch64"
@When[arch == "arm"]
let HOST_ARCH: String = "arm"
@When[arch != "x86_64" && arch != "aarch64" && arch != "arm"]
let HOST_ARCH: String = "wasm32"

@When[os == "Windows"]
let HOST_PLATFORM: String = "w64-mingw32"
@When[os == "macOS"]
let HOST_PLATFORM: String = "apple-darwin"
@When[os == "iOS"]
let HOST_PLATFORM: String = "apple-ios"
@When[os == "Linux" && env == "ohos"]
let HOST_PLATFORM: String = "unknown-linux-ohos"
@When[os == "Linux" && env == "android"]
let HOST_PLATFORM: String = "unknown-linux-android"
@When[os == "Linux" && env != "ohos" && env != "android"]
let HOST_PLATFORM: String = "unknown-linux-gnu"
@When[os != "Windows" && os != "macOS" && os != "iOS" && os != "Linux"]
let HOST_PLATFORM: String = "unknown-wasi"
