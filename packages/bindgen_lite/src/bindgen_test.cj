package bindgen_lite

import std.env.{getVariable, getWorkingDirectory}
import std.fs.*
import std.unittest.*
import std.unittest.testmacro.*

private let example = ##"
#ifndef EXAMPLE_H
#define EXAMPLE_H
#include <stdint.h>
#define MASK (0xffUL) // flags
#define MINIMUM (-4L)
#define MODE 0755
#define BIG 18446744073709551615ULL
#define MESSAGE "hello, \"C\"; /* text */ https://demo/" \
                "世界\n${x}"
#define F(x) ((x) + 1)
#ifdef __cplusplus
extern "C" {
#endif
typedef unsigned int count_t;
typedef count_t size_alias;
typedef enum Color { RED = -2, GREEN, BLUE = 0x10, ALIAS = BLUE, LAST, } Color;
enum Status { OK, FAIL };
extern void reset(void);
extern const char* label(Color color);
extern int consume(const uint8_t *data,
                   size_t len, /* inline */ void *ctx);
extern double scale(double, unsigned long long);
extern size_alias read_count(enum Color type, char **argv);
extern void set_ptr(int32_t **out);
#ifdef __cplusplus
}
#endif
#endif
"##

@Test
func macrosAndComments() {
    let source = generate(example)
    @Expect(source.contains("public const MASK: UInt64 = 255\n"))
    @Expect(source.contains("public const MINIMUM: Int64 = -4\n"))
    @Expect(source.contains("public const MODE: Int64 = 493\n"))
    @Expect(source.contains("public const BIG: UInt64 = 18446744073709551615\n"))
    @Expect(source.contains(#"public const MESSAGE: String = "hello, \"C\"; /* text */ https://demo/世界\n\${x}""#))
    @Expect(!source.contains("EXAMPLE_H"))
    @Expect(!source.contains("const F:"))
}

@Test
func enumValues() {
    let source = generate(example)
    @Expect(source.contains("public type Color = Int32"))
    for ((name, value) in [("RED", -2), ("GREEN", -1), ("BLUE", 16), ("ALIAS", 16), ("LAST", 17), ("OK", 0),
        ("FAIL", 1)]) {
        @Expect(source.contains("public const ${name}: Int32 = ${value}\n"))
    }
    @Expect(generate("typedef enum { A } T;").contains("public type T = Int32"))
}

@Test
func aliasesPointersAndPrototypes() {
    let source = generate(example, packageName: "demo.ffi")
    @Expect(source.startsWith("package demo.ffi\n\n"))
    @Expect(source.contains("public type count_t = UInt32\npublic type size_alias = count_t"))
    @Expect(source.contains("foreign func reset(): Unit"))
    @Expect(source.contains("foreign func label(color: Color): CString"))
    @Expect(source.contains("foreign func consume(data: CPointer<UInt8>, len: UIntNative, ctx: CPointer<Unit>): Int32"))
    @Expect(source.contains("foreign func scale(arg0: Float64, arg1: UInt64): Float64"))
    @Expect(source.contains("foreign func read_count(`type`: Color, argv: CPointer<CString>): size_alias"))
    @Expect(source.contains("foreign func set_ptr(out: CPointer<CPointer<Int32>>): Unit"))
}

@Test
func targetAbi() {
    let header = "extern long call(unsigned long a, intptr_t b);"
    let win = generate(header, target: "x86_64-w64-mingw32")
    let linux = generate(header, target: "aarch64-unknown-linux-gnu")
    @Expect(win.contains("call(a: UInt32, b: IntNative): Int32"))
    @Expect(linux.contains("call(a: UIntNative, b: IntNative): IntNative"))
}

@Test
func unsupportedDeclarations() {
    let header = "static inline int nope(void) { return 0; } typedef void (*cb)(void); " +
        "extern void variadic(int i, ...); extern void unknown(X x); extern int ok(void); int ok(void);"
    @Expect(generate(header), "package bindings\n\nforeign func ok(): Int32\n")
    @Expect(generate("/* #define X 9 */\n#define FLOAT 1.5\n#define A (4+5)\n"), "package bindings\n\n")
}

@Test
func malformedHeader() {
    for (header in ["enum X { BAD = 1 << 2, NEXT };", "enum Y {", "/* missing", "#define A \"missing",
        "#define A 1\n#define A 2", "enum Z { TOO_BIG = 2147483648 };"]) {
        let _ = @ExpectThrows[IllegalArgumentException](generate(header))
    }
    let _ = @ExpectThrows[IllegalArgumentException](generate("", packageName: "pkg\nbad"))
    let _ = @ExpectThrows[IllegalArgumentException](generateFile("file.h", outDir: ""))
    let _ = @ExpectThrows[IllegalArgumentException](generateFile("file.h", fileName: "../escape.cj", outDir: "."))
    let _ = @ExpectThrows[IllegalArgumentException](generateFile("a\nb.h", outDir: "."))
}

@Test
func generateInOutDir() {
    let env = getVariable("OUT_DIR")
    let root = Directory.createTemp(env ?? getWorkingDirectory().toString())
    let input = root.join("example header.h")
    try {
        File.writeTo(input, example.toArray())
        let output = generateFile(input.toString(), outDir: root.toString())
        @Expect(output, root.join("bindings.cj"))
        @Expect(String.fromUtf8(File.readFrom(output)), generate(example))
        File.writeTo(input, "extern int updated(void);".toArray())
        generateFile(input.toString(), outDir: root.toString())
        @Expect(String.fromUtf8(File.readFrom(output)), "package bindings\n\nforeign func updated(): Int32\n")
        File.writeTo(input, "enum Bad { X = missing };".toArray())
        let _ = @ExpectThrows[IllegalArgumentException](generateFile(input.toString(), outDir: root.toString()))
        @Expect(String.fromUtf8(File.readFrom(output)), "package bindings\n\nforeign func updated(): Int32\n")
    } finally {
        remove(root, recursive: true)
    }
}

@Test
func outputDoesNotReplaceDirectory() {
    let root = Directory.createTemp(getVariable("OUT_DIR") ?? getWorkingDirectory().toString())
    try {
        let input = root.join("input.h")
        let destination = root.join("bindings.cj")
        File.writeTo(input, "#define FLAG (1)".toArray())
        Directory.create(destination)
        let _ = @ExpectThrows[IllegalArgumentException](generateFile(input.toString(), outDir: root.toString()))
        @Expect(FileInfo(destination).isDirectory())
    } finally {
        remove(root, recursive: true)
    }
}

@Test
func parenthesizedConstantsAndKeywords() {
    let source = generate("#define type (\"abc\")\r\n#define LIMIT ((0x10u))\nextern int func(int class);")
    @Expect(source.contains("public const `type`: String = \"abc\""))
    @Expect(source.contains("public const LIMIT: UInt64 = 16"))
    @Expect(source.contains("foreign func `func`(`class`: Int32): Int32"))
}
