package shlex

import std.unittest.*
import std.unittest.testmacro.*

@Test
func fragmentsAndEmptyArgs() {
    @Expect(split("cc -DNAME='a b' a\"b\"'' '' \"\"").getOrThrow(), ["cc", "-DNAME=a b", "ab", "", ""])
    @Expect(split(" \t\n").getOrThrow().size, 0)
}

@Test
func commentsAndContinuations() {
    @Expect(split("# ignore '\nfoo#x \\\n # skip\n a\\\nb ''#bar \\#").getOrThrow(), ["foo#x", "ab", "#bar", "#"])
    @Expect(split("\\\n").getOrThrow().size, 0)
}

@Test
func escapesInEachMode() {
    @Expect(split("a\\ b 'a\\ b' \"a\\ b\\\"c\\\\d\\\ne\"").getOrThrow(), ["a b", "a\\ b", "a\\ b\"c\\de"])
    @Expect(split("\"\\$x\\`\" '$x'").getOrThrow(), ["$x`", "$x"])
}

@Test
func malformedInput() {
    for (bad in ["a '", "a \"", "a\\", "\"a\\", "a\0b"]) {
        @Expect(split(bad).isNone())
    }
    @Expect(tryJoin(["ok", "\0"]).isNone())
    let _ = @ExpectThrows[IllegalArgumentException](`quote`("\0"))
    let _ = @ExpectThrows[IllegalArgumentException](quoteWindows("\0"))
}

@Test
func roundTrip() {
    let args = ["clang", "-I路径 abc", "", "$HOME", "a'b", "a\\b", "a\nb", "#", "$(cmd)", "a; b", "`x`", "*", "😀"]
    @Expect(split(tryJoin(args).getOrThrow()).getOrThrow(), args)
    @Expect(tryJoin([]).getOrThrow(), "")
    @Expect(`quote`("a'b"), "'a'\\''b'")
    @Expect(`quote`("-O2"), "-O2")
    @Expect(`quote`(""), "''")
}

@Test
func windowsArguments() {
    @Expect(quoteWindows(""), "\"\"")
    @Expect(quoteWindows("C:\\tools\\"), "C:\\tools\\")
    @Expect(quoteWindows("C:\\my tools\\"), "\"C:\\my tools\\\\\"")
    @Expect(quoteWindows("a\tb"), "\"a\tb\"")
    @Expect(quoteWindows("a\"b"), "\"a\\\"b\"")
    @Expect(quoteWindows("a\\\"b"), "\"a\\\\\\\"b\"")
}

@Test
func adjacentSpecialCharacters() {
    let parts = ["", "'", "\"", "\\", " ", "\t", "\n", "#", "$", "x", "字"]
    for (a in parts) {
        for (b in parts) {
            let args = [a + b, b + a]
            @Expect(split(tryJoin(args).getOrThrow()).getOrThrow(), args)
            @Expect(splitWindows(joinWindows(args)).getOrThrow(), args)
        }
    }
}

@Test
func commentsOption() {
    @Expect(split("a #b 'c d'").getOrThrow(), ["a"])
    @Expect(split("a #b 'c d'", comments: false).getOrThrow(), ["a", "#b", "c d"])
    @Expect(split("a # 'open", comments: false).isNone())
}

@Test
func splitsWindowsArguments() {
    let args = ["C:\\my tools\\cc.exe", "", "a\\\"b", "c d\\", "C:\\tools\\"]
    @Expect(splitWindows(joinWindows(args)).getOrThrow(), args)
    @Expect(splitWindows("cc\t-DNAME=\"two words\"").getOrThrow(), ["cc", "-DNAME=two words"])
    @Expect(splitWindows("cc \"open").isNone())
    @Expect(splitWindows("cc\0").isNone())
}

@Test
func joinsWindowsArguments() {
    @Expect(joinWindows(["/c", "a b", "", "x\\", "c d\\", "q\"t"]), "/c \"a b\" \"\" x\\ \"c d\\\\\" \"q\\\"t\"")
    @Expect(joinWindows([]), "")
    let nul = @AssertThrows(joinWindows(["ok", "a\0b"]))
    @Expect(nul is IllegalArgumentException)
}
