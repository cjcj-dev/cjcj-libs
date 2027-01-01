# which

Look up host tools from `build.cj`. The host controls the search rules even during
cross-compilation.

```cj
import which.{which, whichAll}

let clang = which("clang")          // ?String
let tools = whichAll("clang")      // Array<String> in search order
let local = which("ar", path: "/opt/toolchain/bin:/usr/bin")
```

Results are absolute paths. Tool symlinks keep their original names. Explicit
paths bypass `PATH`. Use `path: None` to disable searching, or `path: ""` to
search just the working directory on POSIX. Repeated candidate strings appear once.

Windows follows `PATHEXT` in order within each directory and defaults to
`.COM;.EXE;.BAT;.CMD`. Use `pathExt: ".EXE;.CMD"` to override it. Empty Windows
PATH entries are skipped. Linux and Apple hosts call POSIX `access` with
`X_OK` to check caller permissions. The SDK's
`FileInfo.canExecute` fallback on other hosts checks the owner execute bit.

`whichIn(name, path, cwd)` and `whichAllIn` resolve relative names and relative `PATH` entries from `cwd`.
