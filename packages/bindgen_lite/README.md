# bindgen_lite

Generate bindings for a small, self-contained C API from `build.cj`.

```cj
import bindgen_lite.generateFile

let output = generateFile("include/example.h", packageName: "demo.ffi", fileName: "api.cj")
```

Relative inputs resolve against `CJPM_MANIFEST_DIR`, or the working directory
outside cjpm. The function returns the written `Path` under `OUT_DIR` and prints
`cjpm::rerun-if-changed=include/example.h` after success. The output directory
must exist. The filename is a single identifier followed by `.cj`. Use
`generate(headerText, packageName: "demo.ffi")` to get the source as a string.
Both functions accept `target:` to override `TARGET` for C `long` sizing.

The input subset includes integer and string object macros, 32-bit enums,
scalar and pointer typedefs, and function prototypes. Enum values can be
implicit, integer literals or references to earlier members. Macro integers
use `Int64` or `UInt64`. Plain `char` maps to `Int8` and `char *` to `CString`.
`size_t` and `ptrdiff_t` use native widths. C `long` uses 32 bits on Windows
and the native width elsewhere. Check these assumptions against the C ABI.

Supply the desired declarations directly. Includes and conditional compilation
are not evaluated. Unsupported macro expressions, structs, variadic functions,
function pointers and unresolved prototypes are skipped. Unsupported enum
initializers and conflicting declarations raise `IllegalArgumentException`.
Compile generated `foreign func` declarations in the calling package and link
the C implementation separately.
