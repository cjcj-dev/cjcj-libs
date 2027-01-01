# cjcj-libs

供 cjpm 构建脚本 `build.cj` 使用的仓颉库（Cangjie libraries for cjpm build scripts）。全部用仓颉编写，只依赖标准库。

| 包 | 用途 | 对应的 Rust crate |
| --- | --- | --- |
| [`build_env`](packages/build_env) | 读取 cjpm 传入的环境变量，输出 `cjpm::*` 指令 | — |
| [`cc`](packages/cc) | 把 C、C++、汇编源码编译成静态库 | `cc` |
| [`cmake`](packages/cmake) | 配置、构建并安装 CMake 工程 | `cmake` |
| [`pkg_config`](packages/pkg_config) | 通过 pkg-config 查找系统库 | `pkg-config` |
| [`fs_glob`](packages/fs_glob) | 按通配符查找文件，原子写入，按需复制 | — |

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

`build.cj` 放在 `cjpm.toml` 旁边，是一个带 `main` 的普通程序。抛出未捕获的异常或返回非零值，都会让构建失败。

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

- 优化级别、调试信息、目标平台和并行数取自 `OPT_LEVEL`、`DEBUG`、`TARGET`、`NUM_JOBS`，可以用同名方法覆盖。
- 相对路径以 `CJPM_MANIFEST_DIR` 为基准。
- 目标文件会缓存。编译命令、源文件以及它包含的非系统头文件的内容都没有变化时，不会重新编译。这些头文件也会出现在 `rerun-if-changed` 中。
- C++ 源码需要调用 `.cpp(true)`，并会链接目标平台默认的 C++ 运行库；用 `.cppLinkStdlib(name)` 可以指定，传入空字符串则不链接。
- `compile` 失败时输出 `cjpm::error` 并抛出 `CcException`。需要自行处理失败时用 `tryCompile`，它返回 `Compiled(path)` 或 `Failed(exception)`。

### 工具链的选择

依次尝试：`.compiler(...)`；`CC`（C++ 为 `CXX`）；目标平台 SDK 中的 Clang；带目标前缀的 GCC，如 `x86_64-w64-mingw32-gcc`；Clang 加 `--target`。本机编译时使用 `cc`、`clang`、`gcc`。归档工具同理，变量名为 `AR`。

`CC`、`CXX`、`AR`、`CFLAGS`、`CXXFLAGS` 都可以针对目标单独设置，以 `aarch64-linux-gnu` 为例，优先级从高到低：

1. `CC_aarch64-linux-gnu`
2. `CC_aarch64_linux_gnu`
3. `TARGET_CC`（本机编译时为 `HOST_CC`）
4. `CC`

`CC` 可以带启动器或参数，如 `CC="ccache clang"`。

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
- 链接指令要由脚本自己输出，因为库不知道工程会安装哪些文件。如果清单中声明了 `links`，还会导出 `root` metadata。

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
    } catch (e: PkgConfigException) {
        warning("未找到 zlib：${e.message}")
    }
    0
}
```

`probe` 成功后输出 `link-search` 和 `link-lib`，返回的 `Library` 包含 `libs`、`linkPaths`、`frameworks`、`frameworkPaths`、`includePaths`、`defines` 和 `version`。

- 版本约束：`atleastVersion("1.2")`、`exactVersion("1.2.11")`、`rangeVersion("1.2", "2.0")`（不含上界）。多次调用以最后一次为准。
- `.statik(true)` 请求静态链接，也可以设置 `ZLIB_STATIC` 或 `PKG_CONFIG_ALL_STATIC`。系统目录（`/usr`）中的库仍然动态链接。
- 设置 `ZLIB_NO_PKG_CONFIG` 可以禁用对 zlib 的查找。
- 交叉编译时要为目标设置 `PKG_CONFIG_SYSROOT_DIR` 或 `PKG_CONFIG`，否则抛出异常，避免误用主机上的库。
- `e.reason` 说明失败原因：`Disabled`、`CrossCompilation`、`NotInstalled` 或 `NotFound`。

`cmake` 和 `pkg_config` 都导出 `Config`。同时使用时请改名：`import cmake.Config as CMakeConfig`。

## build_env：环境变量与指令

```cangjie
import build_env.*
import fs_glob.*

main(): Int64 {
    let generated = outDir().join("version.txt")
    writeIfChanged(generated, "${pkgName()} ${pkgVersion()}\n")
    cjcEnv("DEMO_VERSION_FILE", generated.toString())

    if (targetOs() == "linux" && targetPointerWidth() == 64) {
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
| `numJobs()` | `NUM_JOBS` |
| `optLevel()`、`isDebug()`、`profile()` | `OPT_LEVEL`、`DEBUG`、`PROFILE` |
| `manifestDir()`、`manifestLinks()` | `CJPM_MANIFEST_DIR`、`CJPM_MANIFEST_LINKS` |
| `pkgName()`、`pkgVersion()` | `CJPM_PKG_NAME`、`CJPM_PKG_VERSION` |
| `cjcPath()`、`arPath()`、`sdkRoot()` | `CJPM_CJC`、`CJPM_AR`、`CJPM_SDK_ROOT` |
| `targetOs()`、`targetArch()`、`targetEnv()` | `CJPM_CFG_TARGET_OS`、`CJPM_CFG_TARGET_ARCH`、`CJPM_CFG_TARGET_ENV` |
| `targetFamily()`、`targetPointerWidth()` | `CJPM_CFG_TARGET_FAMILY`、`CJPM_CFG_TARGET_POINTER_WIDTH` |
| `isUnix()`、`isWindows()` | `CJPM_CFG_UNIX`、`CJPM_CFG_WINDOWS` |
| `dep(links, key)` | `DEP_<LINKS>_<KEY>` |

变量缺失或格式错误时抛出 `BuildEnvException`。`manifestLinks()`、`arPath()` 和 `dep()` 返回 `Option`。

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
    stageFiles(manifestDir().join("native/include"), "**/*.h", to: outDir().join("include"))
    0
}
```

- `glob(root, pattern)` 支持 `*`、`?`、`[a-z]`、`[!a-z]`、`{a,b}` 以及匹配任意层目录的 `**`，结果按路径排序，不跟随指向目录的符号链接。
- `atomicWrite` 先写临时文件再改名；`writeIfChanged` 和 `copyIfChanged` 在内容相同时保留原文件及其时间戳。
- `stageFiles` 复制匹配的文件并保持相对路径；`ensureDir` 创建目录及其上级目录。

## 在测试中使用

`Build`、两个 `Config` 都接受自定义的 `BuildEnv` 和 `Directives`，不必修改进程的环境变量：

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

测试需要 `cc`、`ar`、`nm`、`cmake` 和 `pkg-config`；安装了 `clang`、`ninja` 或 MinGW-w64 时会运行相应的用例。

## 许可证

[MIT](LICENSE-MIT) 或 [Apache-2.0](LICENSE-APACHE)，任选其一。`cc`、`cmake`、`pkg_config` 移植自 [cc-rs](https://github.com/rust-lang/cc-rs)、[cmake-rs](https://github.com/rust-lang/cmake-rs) 和 [pkg-config-rs](https://github.com/rust-lang/pkg-config-rs)。
