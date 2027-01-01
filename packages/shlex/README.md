# shlex

```cj
import shlex.{split, `quote`, tryJoin, quoteWindows}

let args = split("clang -I'include dir' -O2").getOrThrow()
let command = tryJoin(args).getOrThrow()
let value = `quote`("a'b")
let windowsArg = quoteWindows("C:\\project files\\")
```

`split` recognizes POSIX word boundaries, quotes, escapes, line continuations
and comments. It leaves variables, wildcards and operators literal. Unclosed
quotes, dangling escapes and NUL return `None`. `tryJoin` and `tryQuote` return
`None` for NUL. The throwing functions `quoteWindows` and `` `quote` `` use
`IllegalArgumentException`. Cangjie requires backticks around its keyword `` `quote` ``.

Pass argument arrays directly to process APIs that accept them. Use `tryJoin`
when a POSIX shell command string is required. `quoteWindows` encodes one
non-program argument for `CommandLineToArgvW`. It does not escape commands
for `cmd.exe` or PowerShell.

`split(line, comments: false)` treats `#` as an ordinary character. `joinWindows(args)` joins the arguments that follow the program name.
