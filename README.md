# cjcj-libs

这 11 个仓颉包供 cjpm 构建脚本 `build.cj` 使用。按需引入即可，无需安装第三方仓颉库。编译、查询和构建命令使用主机上已安装的工具。

| 包 | 常用入口与用途 | Rust 生态参考 |
| --- | --- | --- |
| [`build_env`](packages/build_env) | `outDir()`、`linkLib()` 等：读取环境变量，输出构建指令 | Cargo 构建脚本协议 |
| [`target_lexicon`](packages/target_lexicon) | `Triple.parse()`：解析目标三元组，推导文件名和 SDK 目录 | `target-lexicon` |
| [`which`](packages/which) | `which()`、`whichAll()`：在主机上查找可执行文件 | `which` |
| [`shlex`](packages/shlex) | `split()`、`tryJoin()`：拆分参数和处理引号 | `shlex` |
| [`autocfg`](packages/autocfg) | `AutoCfg().probe()`：探测仓颉或 C 编译器的能力 | `autocfg` |
| [`cc`](packages/cc) | `Build().compile()`：把 C、C++、汇编源码编译成静态库 | `cc` |
| [`cmake`](packages/cmake) | `Config().build()`：配置、构建并安装 CMake 工程 | `cmake` |
| [`ninja`](packages/ninja) | `Runner().run()`：调用 Ninja、Make 或 NMake | `std::process::Command` |
| [`pkg_config`](packages/pkg_config) | `Config().probe()`：通过 pkg-config 查找系统库 | `pkg-config` |
| [`vcpkg`](packages/vcpkg) | `Config().findLibrary()`：查找 vcpkg 已安装的目标库 | `vcpkg` |
| [`fs_glob`](packages/fs_glob) | `glob()`、`stageFiles()`：匹配、复制文件，按需写入 | `glob` |

从 C 头文件生成仓颉 FFI 声明请使用社区工具 [cjbind](https://github.com/cjbind/cjbind)，本仓库不提供绑定生成。

## 引入依赖

构建脚本的依赖写在 `[build-dependencies]` 中，需要支持该字段的 cjpm：

```toml
[package]
  name = "demo"
  version = "0.1.0"
  cjc-version = "1.1.0"
  output-type = "static"
  links = "demo"          # 仅在需要向下游导出 metadata 时填写

[build-dependencies]
  cc = { git = "https://github.com/cjcj-dev/cjcj-libs.git", branch = "main" }
  build_env = { git = "https://github.com/cjcj-dev/cjcj-libs.git", branch = "main" }
```

`build.cj` 放在 `cjpm.toml` 旁边，是一个带 `main` 的普通程序。抛出未捕获的异常或返回非零值，都会让构建失败。下列示例相互独立，使用前请把示例中直接导入的工作区包按上面的写法加入 `[build-dependencies]`。

## target_lexicon：识别目标平台

```cangjie
import build_env.cjcEnv
import target_lexicon.Triple

main(): Int64 {
    let platform = Triple.fromEnv().getOrThrow()
    cjcEnv("SDK_SUBDIR", platform.cangjieTargetDir())
    cjcEnv("PLUGIN_NAME", platform.dylibName("demo"))
    0
}
```

`Triple.parse` 遇到未知或不完整的三元组时返回 `None`。`toString()` 保留原始拼写；判断平台时用 `arch`、`os`、`environment` 或 `isWindows()` 等。Android 和 OpenHarmony 的 `os` 都是 Linux，通过 `environment` 区分。

`Triple.fromEnv()` 依次读取 `CJPM_TARGET` 和 `TARGET`，`Triple.host()` 返回编译脚本时的宿主平台（musl 也报告为 `gnu`）。`exeName`、`dylibName` 和 `staticlibName` 生成完整文件名，`pointerWidth()` 和 `endianness()` 返回指针宽度和字节序。

## which：查找主机工具

```cangjie
import which.*
import build_env.*

main(): Int64 {
    let bundled = whichIn("clang", "tools/bin", manifestDir().toString())
    let compiler = bundled ?? which("clang") ?? which("cc").getOrThrow()
    cjcEnv("DEMO_CC", compiler)
    0
}
```

`which` 返回首个匹配项的绝对路径，`whichAll` 按搜索顺序返回所有匹配项。交叉编译时仍按主机规则搜索。可以传入 `path:` 覆盖 `PATH`，在 Windows 上还可用 `pathExt:` 覆盖 `PATHEXT`。

`whichIn(name, path, cwd)` 和 `whichAllIn` 以 `cwd` 为起点解析相对名称和 `path` 中的相对目录，适合查找随工程提供的工具。

## shlex：解析参数

```cangjie
import build_env.*
import shlex.{split, tryJoin}

main(): Int64 {
    let flags = BuildEnv.current.get("DEMO_FLAGS") ?? "-I'include dir' -O2"
    let args = split(flags, comments: false).getOrThrow()
    cjcEnv("DEMO_FLAGS", tryJoin(args).getOrThrow())
    rerunIfEnvChanged("DEMO_FLAGS")
    0
}
```

`split` 遵循 POSIX 引号和转义规则，不展开变量或通配符。引号不配对时返回 `None`。调用进程时直接传参数数组；只有需要命令字符串时才用 `tryJoin`。`quoteWindows` 处理单个 Windows 参数，不处理 cmd.exe 或 PowerShell 语法。

默认把 `#` 开头的内容当作注释，`comments: false` 关闭这一行为。`joinWindows` 连接多个 Windows 参数，`splitWindows` 将其拆回参数数组。

## autocfg：探测编译器能力

```cangjie
import autocfg.*
import build_env.cjcEnv

main(): Int64 {
    let cj = AutoCfg()
    cjcEnv("DEMO_COMPILER", cj.version())
    cj.emitFlagCfg("-O2", "has_o2")
    cj.probeVersion("1.1.0", cfg: "since_1_1")
    cj.probeImport("std.collection.ArrayList", cfg: "has_array_list")
    cj.probe("package probe\npublic func f(): ?Int64 { Some(1) }", cfg: "has_option")
    let c = AutoCfg(compiler: Compiler.Cc)
    c.probe("_Static_assert(sizeof(int) >= 4, \"int\");", flags: ["-std=c11"], cfg: "has_int32")
    0
}
```

`version()` 返回编译器 `--version` 的首行。仓颉编译器依次取 `CJPM_CJC`、`CJC`、`cjc`；C 编译器和参数沿用 `cc` 包的工具链选择规则。`probe` 接受完整源码，`probeFlag` 自带最小示例。每次在 `OUT_DIR` 下单独编译并清理，不运行目标程序。

两种探测都返回 `Bool`。只有探测成功且指定了 `cfg:` 时才输出指令，如 `cjpm::cjc-cfg=has_o2`。当前 cjpm 契约使用 `cjc-cfg`；需要 `cjpm::cj-cfg` 拼写的脚本可用 `AutoCfg(shortCfg: true)`。探测选项不会自动应用到正式构建。

`emitFlagCfg` 等同于带 `cfg:` 的 `probeFlag`；`emitCfg(key, value:)` 不探测，直接输出。`probeVersion` 只比较版本号的数字部分，`probeImport` 检查仓颉包或 C 头文件是否可用。目标平台默认取 `CJPM_TARGET` 或 `TARGET`，可用 `AutoCfg(target: ...)` 覆盖。

## cc：编译 C/C++

```cangjie
import cc.*

main(): Int64 {
    Build()
        .files(["native/add.c", "native/mul.c"])
        .include("native/include")
        .define("DEMO_VERSION", "3")
        .std("c11")
        .flagIfSupported("-fno-semantic-interposition")
        .compile("demo")
    0
}
```

`compile("demo")` 在 `OUT_DIR` 中生成 `libdemo.a`，返回它的路径，并输出：

```text
cjpm::link-search=native=<OUT_DIR>
cjpm::link-lib=static=demo
cjpm::rerun-if-changed=native/add.c
...
```

- 优化级别、调试信息、目标平台和并行数取自 `OPT_LEVEL`、`DEBUG`、`CJPM_TARGET`（未设置时取 `TARGET`）、`NUM_JOBS`，可以用同名方法覆盖。
- 相对路径以 `CJPM_MANIFEST_DIR` 为基准。
- C/C++ 目标文件的缓存检查编译器、命令和依赖文件列出的输入，包括系统头文件。这些头文件也会出现在 `rerun-if-changed` 中。依赖文件缺失或不可读时不缓存。汇编源码每次都重新编译。
- C++ 源码需要调用 `.cpp(true)`，并会链接目标平台默认的 C++ 运行库；用 `.cppLinkStdlib(name)` 可以指定，传入空字符串则不链接。
- `.emitMetadata(false)` 关闭链接和重建指令，`.staticFlag(true)` 传入 `-static`，`.object(path)` 加入已编译的目标文件。汇编源码忽略 `-std=` 和警告选项，但保留 `-Wa,` 与 `-Wp,`。
- `compile` 失败时输出 `cjpm::error` 并抛出 `CcException`。需要自行处理失败时用 `tryCompile`，它返回 `Compiled(path)` 或 `Failed(exception)`。

### 工具链的选择

依次尝试：`.compiler(...)`；`CC`（C++ 为 `CXX`）；目标平台 SDK 中的 Clang；带目标前缀的 GCC，如 `x86_64-w64-mingw32-gcc`；Clang 加 `--target`。本机编译时使用 `cc`、`clang`、`gcc`。归档工具同理，变量名为 `AR`。

`CC`、`CXX`、`AR`、`CFLAGS`、`CXXFLAGS` 都可以针对目标单独设置，以 `aarch64-linux-gnu` 为例，优先级从高到低：

1. `CC_aarch64-linux-gnu`
2. `CC_aarch64_linux_gnu`
3. `TARGET_CC`（本机编译时为 `HOST_CC`）
4. `CC`

`CC` 可以带启动器或参数，如 `CC='ccache "my tools/clang"'`。在 POSIX 主机上，`CC`、`CXX`、`CFLAGS` 和 `CXXFLAGS` 按引号和转义拆分，不把 `#` 当作注释。引号未闭合时报错。

| 目标 | 相关变量 |
| --- | --- |
| macOS、iOS | `SDKROOT`（未设置时在 Apple 主机上调用 `xcrun`）、`MACOSX_DEPLOYMENT_TARGET`、`IPHONEOS_DEPLOYMENT_TARGET` |
| Android | `ANDROID_NDK_HOME`、`ANDROID_NDK_ROOT`、`ANDROID_PLATFORM` |
| OpenHarmony | `OHOS_SDK_NATIVE`、`OHOS_NDK_HOME`、`OHOS_SDK_HOME` |
| WASI | `WASI_SDK_PATH`、`WASI_SYSROOT` |
| 其他交叉目标 | `CROSS_COMPILE` |

仓颉在 Windows 上使用 MinGW，因此不支持 MSVC 目标，遇到时会直接报错。

## cmake：构建 CMake 工程

```cangjie
import build_env.*
import cmake.Config

main(): Int64 {
    let prefix = Config("vendor/greet")
        .define("BUILD_SHARED_LIBS", "OFF")
        .undefine("GREET_LEGACY")
        .cflag("-DGREET_STATIC")
        .build()
    linkSearch(prefix.join("lib"), kind: SearchKind.Native)
    linkLib("greet", kind: LinkKind.Static)
    0
}
```

`build()` 执行配置、编译和 `install`，返回安装前缀，默认为 `OUT_DIR`。

- 构建类型由 `OPT_LEVEL` 和 `DEBUG` 推导，可用 `.profile("Release")` 覆盖。
- 安装了 Ninja 时默认使用 Ninja，可用 `.generator(...)` 或 `CMAKE_GENERATOR` 指定。
- 交叉编译时自动设置 `CMAKE_SYSTEM_NAME`、编译器和 macOS 架构等变量；Android 与 OpenHarmony 使用各自 SDK 自带的 toolchain 文件。用 `.define(...)` 显式设置的变量优先。
- `.buildTarget(name)` 构建指定目标而不是 `install`；`.noBuildTarget(true)` 只构建默认目标，不安装。
- `.undefine(name)` 传入 `-U`，并取消先前设置的值和本库的默认值；`.asmflag(flag)` 设置汇编选项。`CMAKE_SYSROOT` 可以用 `.define(...)` 或同名环境变量设置，后者支持按目标区分。
- `.alwaysConfigure(false)` 在构建目录已配置时跳过配置步骤。此时改动的选项不会生效，删除构建目录后才会重新配置。
- 链接指令要由脚本自己输出，因为库不知道工程会安装哪些文件。如果清单中声明了 `links`，还会导出 `root` metadata。

## ninja：执行现有构建文件

```cangjie
import ninja.*

main(): Int64 {
    Runner().dir("native").target("demo").env("MODE", "release").keepGoing(true).run()
    0
}
```

上例在 `CJPM_MANIFEST_DIR/native` 下执行 `ninja -j<NUM_JOBS> -k 0 demo`。使用 `Runner(tool: Tool.Make)` 或 `Runner(tool: Tool.NMake)` 可切换工具。默认读 `NINJA`、`MAKE` 或 `NMAKE`，也可用 `.program(path)` 指定可执行文件。

`NUM_JOBS` 缺失时默认单任务，`.jobs(n)` 可以覆盖；NMake 不传 `-j`。可多次调用 `.arg()` 和 `.target()`，每次传一个参数或目标。子进程继承当前环境，`.env()` 只覆盖子进程变量。`run()` 返回 `CommandOutput`，退出码非零时抛出带命令和输出的 `BuildException`。

`.buildFile(path)`、`.keepGoing(true)` 和 `.dryRun(true)` 会转换成所选工具的选项，例如 Ninja 的 `-f`、`-k 0`、`-n` 和 NMake 的 `/F`、`/K`、`/N`。`.command()` 返回将要执行的程序和参数，不会启动进程。

## pkg_config：查找系统库

```cangjie
import build_env.*
import pkg_config.*

main(): Int64 {
    try {
        let zlib = Config().atleastVersion("1.2").probe("zlib")
        for (dir in zlib.includePaths) {
            metadata("include", dir.toString())
        }
        metadata("cflags", String.join(zlib.cflags, delimiter: " "))
    } catch (e: PkgConfigException) {
        warning("未找到 zlib：${e.message}")
    }
    0
}
```

`probe` 成功后输出 `link-search` 和 `link-lib`，返回的 `Library` 包含 `libs`、`linkPaths`、`frameworks`、`frameworkPaths`、`includePaths`、`defines`、`linkArgs`、`linkFiles`、`cflags` 和 `version`。

- 版本约束：`atleastVersion("1.2")`、`exactVersion("1.2.11")`、`rangeVersion("1.2", "2.0")`（不含上界）。多次调用以最后一次为准。
- `.statik(true)` 请求静态链接，也可以设置 `ZLIB_STATIC` 或 `PKG_CONFIG_ALL_STATIC`。系统目录（`/usr`）中的库仍然动态链接。
- `.emitMetadata(false)`（或 `cjpmMetadata`、`cargoMetadata`）关闭链接指令，`.envMetadata(false)` 关闭环境变量的重建指令。
- 设置 `ZLIB_NO_PKG_CONFIG` 可以禁用对 zlib 的查找。
- 交叉编译时要为目标设置 `PKG_CONFIG_SYSROOT_DIR` 或 `PKG_CONFIG`，否则抛出异常，避免误用主机上的库。
- `e.reason` 说明失败原因：`Disabled`、`CrossCompilation`、`NotInstalled` 或 `NotFound`。

## vcpkg：查找已安装的库

```cangjie
import vcpkg.Config
import build_env.cjcEnv

main(): Int64 {
    let z = Config().dynamic(false).findLibrary("z")
    cjcEnv("ZLIB_INCLUDE", z.includeDir.toString())
    0
}
```

传入链接名而不是端口名。例如 Linux 上的 `libz.a` 对应 `z`。查找范围为 `VCPKG_ROOT/installed/<triplet>/lib`，`.debug(true)` 改查 `debug/lib`。找到文件才输出 `link-search` 和 `link-lib`。返回值包含 `triplet`、`includeDir`、`linkFile`，不安装端口或解析传递依赖。

`.dynamic(true)` 或 `.dynamic(false)` 指定优先动态库还是静态库，未指定时读取 `VCPKG_DYNAMIC`（`1`/`0`），都没有时优先动态库。未显式指定 triplet 时会依次尝试该平台的动态和静态 triplet。`.installedDir(path)` 改用清单模式的 `vcpkg_installed` 目录，`.emitMetadata(false)` 关闭链接指令，`.envMetadata(true)` 输出环境变量的重建指令。返回值中的 `binDir` 是 DLL 目录，`kind` 是库类型。

可以用 `.triplet("x64-windows-static")` 显式指定目录，其次读取 `VCPKG_TARGET_TRIPLET`。本机编译时再读取 `VCPKG_DEFAULT_TRIPLET`；交叉编译时，只有它与目标平台一致才会采用。否则根据 `CJPM_TARGET`（未设置时取 `TARGET`）推导，例如 `x86_64-unknown-linux-gnu` 对应 `x64-linux`，`aarch64-apple-darwin` 对应 `arm64-osx`，`x86_64-w64-mingw32` 对应 `x64-mingw-dynamic`。找不到目标库时抛出 `VcpkgException`，不回退到主机目录。

`x86_64-unknown-linux-gnux32` 使用 32 位指针，不能使用 `x64-linux` 默认目录。请用 `.triplet(...)` 或 `VCPKG_TARGET_TRIPLET` 指定对应的 triplet。

`cmake`、`pkg_config` 和 `vcpkg` 都导出 `Config`。同时使用时请改名，例如 `import cmake.Config as CMakeConfig`。

## build_env：环境变量与指令

```cangjie
import build_env.*
import fs_glob.*

main(): Int64 {
    let generated = outDir().join("version.txt")
    writeIfChanged(generated, "${pkgName()} ${pkgVersion()}\n")
    cjcEnv("DEMO_VERSION_FILE", generated.toString())

    if (targetOs() == "linux" && targetPointerWidth() == 64 && targetEndian() == "little") {
        cjcCfg("fast_path")
    }
    if (let Some(root) <- dep("openssl", "root")) {
        linkSearch("${root}/lib", kind: SearchKind.Native)
    }
    rerunIfEnvChanged("DEMO_TRACE")
    rerunIfChanged("build.cj")
    0
}
```

读取函数与变量的对应关系：

| 函数 | 变量 |
| --- | --- |
| `outDir()` | `OUT_DIR` |
| `target()`、`host()` | `TARGET`、`HOST` |
| `cjpmTarget()`、`effectiveTarget()` | `CJPM_TARGET`；后者在未设置时取 `TARGET` |
| `numJobs()` | `NUM_JOBS` |
| `optLevel()`、`isDebug()`、`profile()` | `OPT_LEVEL`、`DEBUG`、`PROFILE` |
| `manifestDir()`、`manifestLinks()` | `CJPM_MANIFEST_DIR`、`CJPM_MANIFEST_LINKS` |
| `pkgName()`、`pkgVersion()` | `CJPM_PKG_NAME`、`CJPM_PKG_VERSION` |
| `cjcPath()`、`arPath()`、`sdkRoot()` | `CJPM_CJC`（未设置时取 `CJC`）、`CJPM_AR`、`CJPM_SDK_ROOT` |
| `cjpmPath()` | `CJPM` |
| `targetOs()`、`targetArch()`、`targetEnv()` | `CJPM_CFG_TARGET_OS`、`CJPM_CFG_TARGET_ARCH`、`CJPM_CFG_TARGET_ENV` |
| `targetFamily()`、`targetPointerWidth()` | `CJPM_CFG_TARGET_FAMILY`、`CJPM_CFG_TARGET_POINTER_WIDTH` |
| `targetEndian()` | `CJPM_CFG_TARGET_ENDIAN`；未设置时由目标三元组推导 |
| `isUnix()`、`isWindows()` | `CJPM_CFG_UNIX`、`CJPM_CFG_WINDOWS` |
| `dep(links, key)` | `DEP_<LINKS>_<KEY>` |

变量缺失或格式错误时抛出 `BuildEnvException`。`cjpmTarget()`、`cjpmPath()`、`manifestLinks()`、`arPath()` 和 `dep()` 返回 `Option`。当前 cjpm 不设置 `CJPM_TARGET`、`CJPM` 和 `CJPM_CFG_TARGET_ENDIAN`。

输出函数：`rerunIfChanged`、`rerunIfEnvChanged`、`linkLib`、`linkSearch`、`linkArg`、`cjcArg`、`cjcCfg`、`cjcEnv`、`metadata`、`warning`、`error`。

脚本一旦输出任何 `rerun-if-*` 指令，cjpm 就不再监视整个包，此时要列出脚本依赖的全部文件和变量。

## fs_glob：文件工具

```cangjie
import build_env.*
import cc.*
import fs_glob.*

main(): Int64 {
    let sources = glob(manifestDir(), "native/**/*.{c,S}")
    Build().files(sources).include("native/include").compile("demo")
    emitRerunIfChanged(manifestDir(), "native/include/**/*.h")
    stageFiles(manifestDir().join("native/include"), "**/*.h", to: outDir().join("include"))
    0
}
```

- `glob(root, pattern)` 支持 `*`、`?`、`[a-z]`、`[!a-z]`（也可写作 `[^a-z]`）、`{a,b}`、反斜杠转义以及匹配任意层目录的 `**`，结果按路径排序，不跟随指向目录的符号链接，跳过无法读取的目录。
- `glob(pattern)` 接受绝对路径，或相对当前工作目录的模式；`matchPattern(pattern, path)` 只匹配字符串，不访问文件系统。
- `emitRerunIfChanged` 为每个匹配的文件输出 `rerun-if-changed`。之后新增的文件不会触发重建，需要时请另外监视所在目录。
- `atomicWrite` 先写临时文件再改名；`writeIfChanged` 和 `copyIfChanged` 在内容相同时保留原文件及其时间戳。
- `stageFiles` 复制匹配的文件并保持相对路径。路径不存在时跳过，遍历遇到权限或 I/O 错误时抛出异常。`ensureDir` 创建目录及其上级目录。

## 在测试中使用

`cc.Build`、三个 `Config` 和 `AutoCfg` 都接受自定义的 `BuildEnv` 和 `Directives`，不必修改进程的环境变量。以 `cc` 为例：

```cangjie
let lines = ArrayList<String>()
let env = BuildEnv(HashMap<String, String>([("TARGET", "x86_64-w64-mingw32"), ("HOST", "x86_64-unknown-linux-gnu")]))
let build = Build(env, directives: Directives({line: String => lines.add(line)}))
```

## 开发

```shell
cjpm build
cjpm test
```

完整测试以 x86_64 Linux 为主机，需要 `cjc`、`cc`、`ar`、`nm`、`cmake`、`make` 和 `pkg-config`；安装了 `clang`、`ninja` 或 MinGW-w64 时会运行相应的用例。vcpkg 目录由测试创建，无需联网安装端口。

## 许可证

[MIT](LICENSE-MIT) 或 [Apache-2.0](LICENSE-APACHE)，任选其一。`cc`、`cmake`、`pkg_config` 移植自 [cc-rs](https://github.com/rust-lang/cc-rs)、[cmake-rs](https://github.com/rust-lang/cmake-rs) 和 [pkg-config-rs](https://github.com/rust-lang/pkg-config-rs)。
