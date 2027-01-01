# target_lexicon

Read `TARGET` or `HOST` from a build script and parse it with `Triple.parse` or `parse`.
Both return `?Triple`. Unknown component names and malformed inputs return `None`.
The parser recognizes common LLVM and Cangjie targets and does not check that a
specific SDK supports every combination.

```cj
import std.env.getVariable
import target_lexicon.Triple

let target = Triple.parse(getVariable("TARGET").getOrThrow()).getOrThrow()
let sdkDir = target.cangjieTargetDir()
let library = target.dylibPrefix() + "demo" + target.dylibSuffix()
```

`toString()` retains the original spelling, including omitted vendors and OS versions.
Use `arch`, `vendor`, `os`, `environment` and `binaryFormat` for comparisons. Android
and OHOS use Linux with a distinct environment. `pointerWidth()` returns bits.
`isUnix()`, `isWindows()`, `isDarwin()` and `isWasm()` classify the target.

`exeSuffix()` and `staticlibSuffix()` include the dot when applicable. MinGW static
archives use `.a` and MSVC libraries use `.lib`. Wasm module names use `.wasm`.
`cangjieTargetDir()` names the SDK subdirectory, such as `linux_x86_64_cjnative`,
`linux_ohos_aarch64_cjnative` or `wasm32_wasip3_cjnative`.

`Triple.host()` returns the host, and `Triple.fromEnv()` reads `CJPM_TARGET` or `TARGET`. `endianness()` returns the byte order; `exeName`, `dylibName` and `staticlibName` build file names.
