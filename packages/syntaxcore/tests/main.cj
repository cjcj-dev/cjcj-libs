import cjsyntax.*

private type T = TokenKind
private type E = EntryPoint

private func clean(code: String, entry: EntryPoint): Bool {
    let result = parseText(Source(code), entry)
    for (d in result.diagnostics) { println("${code} at ${d.span.begin}: ${d.message}") }
    return result.diagnostics.size == 0 && result.nextInputOrdinal == result.stream.ordinal(result.stream.size - 1)
}

private func association(op: String, right: Bool): Bool {
    let result = parseText(Source("a " + op + " b " + op + " c"), E.Expression)
    var depth = 0
    var refs = 0
    var depths = 0
    for (e in result.events) {
        match (e.kind) {
            case StartNode => depth++
            case FinishNode => depth--
            case EventKind.Token where e.tokenKind == T.IDENTIFIER => refs++; depths = depths * 10 + depth
            case _ => ()
        }
    }
    return result.diagnostics.size == 0 && refs == 3 && depth == 0 && depths == (if (right) { 344 } else { 443 })
}

private func splitViews(): Bool {
    for ((op, parts) in [("??", [T.QUEST, T.QUEST]), (">>", [T.GT, T.GT]), (">=", [T.GT, T.ASSIGN]),
        (">>=", [T.GT, T.GT, T.ASSIGN]), ("=>", [T.ASSIGN, T.GT]), ("<-", [T.LT, T.SUB])]) {
        let cur = TokenCursor(lex(Source("x\n" + op + " y")))
        cur.advance()
        let mark = cur.checkpoint()
        for (i in 0..parts.size) {
            if (cur.ordinal != 2 || cur.span.begin != i + 2 || !cur.take(parts[i])) { return false }
        }
        if (cur.ordinal != 3) { return false }
        cur.rollback(mark)
        if (!cur.newlineBefore || !cur.take(parts[0])) { return false }
        let mid = cur.checkpoint()
        cur.advance()
        cur.rollback(mid)
        if (cur.span.begin != 3 || cur.ordinal != 2 || cur.newlineBefore || !cur.take(parts[1])) { return false }
    }
    return true
}

private func fragments(): Bool {
    let prefix = parseText(Source("a\n?? b"), E.Fragment)
    let generic = parseText(Source("A<B<C>>= 1"), E.Type)
    let offset = parseText(Source("x: A<B>"), E.Type, options: ParserOptions(startFrom: 2))
    let explicit = parseTokens([Token(T.INTEGER_LITERAL, "1"), Token(T.END, "")], E.Expression)
    return prefix.nextInputOrdinal == 2 && generic.nextInputOrdinal == 5 && offset.nextInputOrdinal == 6 &&
        explicit.nextInputOrdinal == 1 && generic.diagnostics.size == 0 && prefix.diagnostics.size == 0
}

private func identifiers(): Bool {
    for (i in 0xff10..0xff1a) {
        if (UnicodeXID.isStart(UInt32(i)) || !UnicodeXID.isContinue(UInt32(i))) { return false }
    }
    let s = lex(Source("９x x９"))
    return s.kind(0) == T.ILLEGAL && s.diagnostics.size == 1 && s.raw(3) == "x９"
}

private func backticks(): Bool {
    let s = lex(Source("import `a-b.c`.*"))
    return s.kind(2) == T.PACKAGE_IDENTIFIER && s.value(2) == "a-b.c" && s.raw(2) == "`a-b.c`" &&
        parse(s, E.File).diagnostics.isEmpty()
}

private func strings(): Bool {
    let s = lex(Source(###""${##"}"## + "${x}" /* } */}""###))
    let holes = s.interpolations(0)
    let j = lex(Source(#"J"${1}""#))
    return s.diagnostics.isEmpty() && holes.size == 1 && holes[0].value(0) == "}" &&
        holes[0].interpolations(4).size == 1 && j.kind(0) == T.JSTRING_LITERAL && j.interpolations(0).isEmpty() &&
        j.value(0) == #"${1}"# && parse(s, E.Expression).interpolations.size == 1
}

private func escapes(): Bool {
    for (bad in ["000000001", "D800", "DFFF", "110000", "FFFFFFFF", ""]) {
        if (lex(Source("\"\\u{" + bad + "}\"")).diagnostics.isEmpty()) { return false }
    }
    return lex(Source("\"\\u{00000041}\\n\"")).value(0) == "A\n"
}

private func rawWidth(): Bool {
    let hashes = "#" * 65536
    let token = lex(Source(hashes + "'raw'" + hashes)).token(0)
    return token.quoteForm == b'\'' && token.delimiter == 65536u32 && token.value == "raw"
}

private func numbers(): Bool {
    for (lit in ["0x1.fp4", "0x1.fp-4", "0x.3p3", "0X1.Fp2", "0x1_0.f_fp1_0", "1.5e-3f32", ".5"]) {
        let s = lex(Source(lit))
        if (s.kind(0) != T.FLOAT_LITERAL || s.size != 2 || !s.diagnostics.isEmpty()) { return false }
    }
    return clean("0x1.abs()", E.Expression) && clean("1..2", E.Expression)
}

private func malformedTokens(): Bool {
    for (lit in ["0x1.8", "0x_1", "0x1p4f32", "0_1", "0b12", "0o7.0", "1.2.3", "1f32", "1e+5", "1u9",
        "r'ab'", "b'é'", "/*", "`bad", "a+&b", "a**&=b", "$if", "a\\b"]) {
        if (lex(Source(lit)).diagnostics.isEmpty()) { println("accepted ${lit}"); return false }
    }
    return true
}

private func malformedExpressions(): Bool {
    for (code in ["a < b < c", "a..b..c", "a = b = c", "a + b = 1", "1 = a", "a?", "a++ ++", "1++", "-\na",
        "{ => a b }", "{ a }", "try { a }", "match (a) { case 1 => }", "quote\n(a)", "quote($(return a))", "@M", "x.\n1"]) {
        if (parseText(Source(code), E.Expression).diagnostics.isEmpty()) { println("accepted ${code}"); return false }
    }
    return true
}

private func malformedDeclarations(): Bool {
    for (code in ["interface I { var a: Int64 }", "struct S { const a = 0 }", "var a: Int64", "enum E { a() }",
        "func f()() {}", "func f(n: Int64 = 0) {}", "func f(a!: A, b: B) {} "]) {
        if (parseText(Source(code), E.File).diagnostics.isEmpty()) { println("accepted ${code}"); return false }
    }
    return clean("struct S { static const a = 0 }\nfunc f(a: A, b!: B) {}", E.File)
}

private func trivia(): Bool {
    let code = "\t/* a /* b */ c */\r\nlet x = 1 // tail\r\n  "
    let result = parseText(Source(code), E.File)
    let buf = StringBuilder()
    for (e in result.events) {
        if (let EventKind.Token <- e.kind) {
            let s = e.span(result.stream)
            buf.append(code[s.begin..s.end])
        }
    }
    return result.stream.roundTrip() == code && result.diagnostics.isEmpty() && buf.toString() == code
}

private func positions(): Bool {
    let s = Source("a\r\n名前+1", fileID: 37)
    let tokens = lex(s)
    let plus = tokens.origin(3)
    let lines = LineMap(s)
    return plus.fileID == 37 && plus.begin == 9 && lines.position(9) == (2, 3) &&
        lines.position(9, byteColumn: true) == (2, 7) && tokens.kind(3).code == 12
}

private func modal(): Bool {
    let input = [Token(T.AT, "@"), Token(T.NL, "\n"), Token(T.BITNOT, "~"), Token(T.IDENTIFIER, "local")]
    return clean("(A@local!) -> B@~local", E.Type) && TokenLayout.refreshPos(input).source.text == "@\n~local" &&
        parseText(Source("A@local!=1"), E.Type).nextInputOrdinal == 3 &&
        parseText(Source("A@~ local"), E.Type).nextInputOrdinal == 1 &&
        !parseText(Source("A@local?"), E.Type, options: ParserOptions(localMode: false)).diagnostics.isEmpty()
}

private func structured(): Bool {
    let t = Token(T.IDENTIFIER, "if", value: "alias", origin: Span(9, 12, 14), ordinal: 7)
    let r = parseTokens([t], E.Expression)
    return r.diagnostics.size == 0 && r.stream.kind(0) == T.IDENTIFIER && r.stream.origin(0).begin == 12 &&
        r.stream.origin(0).fileID == 9 && r.stream.value(0) == "alias" && r.nextInputOrdinal == 8
}

private func joinedOperators(): Bool {
    let gt = Token(T.GT, ">")
    let x = Token(T.IDENTIFIER, "x")
    let q = Token(T.QUEST, "?")
    for (tokens in [[x, gt, gt, x], [x, q, q, x], [x, gt, Token(T.ASSIGN, "="), x]]) {
        let r = parseTokens(tokens, E.Expression)
        if (r.diagnostics.size != 0 || r.nextInputOrdinal != 4) { return false }
    }
    return true
}

private func importedHoles(): Bool {
    let t = Token(T.STRING_LITERAL, #""${a + b}""#)
    let r = parseTokens([t], E.Expression)
    let again = parseTokens([r.stream.token(0)], E.Expression)
    return r.diagnostics.size == 0 && r.interpolations.size == 1 && again.interpolations.size == 1 &&
        again.interpolations[0].stream.raw(0) == "a"
}

private func macroParam(): Bool {
    let r = parseText(Source("func f(@M a: A, b: B) {}"), E.Declaration)
    var wrapped = 0
    var normal = 0
    for (e in r.events) {
        match (e.node) {
            case MacroExpandParam => wrapped++
            case Parameter => normal++
            case _ => ()
        }
    }
    return wrapped == 1 && normal == 1 && r.diagnostics.isEmpty()
}

private func recovery(): Bool {
    let r = parseText(Source("let = 1\nfunc ok() {}", fileID: 7), E.File)
    var missing = false
    var error = false
    var recovered = false
    for (e in r.events) {
        if (let EventKind.Missing <- e.kind) { missing = true }
        if (let EventKind.Error <- e.kind) { error = true }
        if (let SyntaxKind.Function <- e.node) { recovered = true }
    }
    return missing && error && recovered && r.diagnostics[0].span.begin == 4 && r.diagnostics[0].span.fileID == 7
}

main(): Int64 {
    let cases: Array<(String, () -> Bool)> = [
        ("power", { => association("**", true) }), ("coalescing", { => association("??", true) }),
        ("subtraction", { => association("-", false) }), ("split views", splitViews), ("fragment counts", fragments),
        ("identifier ranges", identifiers), ("backtick package", backticks), ("literal holes", strings),
        ("unicode escapes", escapes), ("delimiter width", rawWidth), ("lossless trivia", trivia),
        ("positions", positions), ("local modes", modal), ("structured tokens", structured),
        ("adjacent macro operators", joinedOperators), ("imported holes", importedHoles),
        ("macro parameter", macroParam), ("recovery", recovery),
        ("nested generics", { => clean("Array<Array<Int64>>", E.Type) }),
        ("generic rollback", { => clean("a < b ?? c", E.Expression) && clean("a < (b >> c)", E.Expression) }),
        ("hex float", numbers), ("malformed tokens", malformedTokens), ("malformed expressions", malformedExpressions),
        ("malformed declarations", malformedDeclarations),
        ("invalid package modifier", { => !parseText(Source("private package hidden"), E.File).diagnostics.isEmpty() }),
        ("modifiers", { => clean("static mut prop p: Int64", E.Declaration) &&
            !parseText(Source("static mut func f() {}"), E.Declaration).diagnostics.isEmpty() }),
        ("imports", { => clean("package a::b\nimport a::d.{Foo as F, Bar}\nfeatures { x.y }", E.File) }),
        ("pattern", { => clean("Some((a, _: Int64))", E.Pattern) }),
        ("statement", { => clean("if (let Some(x) <- y) { return x }", E.Statement) }),
        ("parameter", { => clean("x!: Int64 = 1", E.Parameter) }),
        ("primary constructor", { => clean("public A(let a: B) {}", E.PrimaryConstructor) }),
        ("const constructor", { => clean("struct T { private const T(let n: Int64) {} }", E.File) }),
        ("contextual constructor", { => clean("class public { public public(abstract: Int64) {} }", E.File) &&
            clean("sealed class sealed { sealed() {} }", E.File) }),
        ("property member", { => clean("set(v) { x = v }", E.PropertyMember) }),
        ("annotation", { => clean("@Deprecated[message: \"old\"]", E.Annotation) }),
        ("annotation arguments", { => clean("[x: 1, y: 2]", E.AnnotationArguments) }),
        ("custom annotation", { => clean("@!Trace[x: 1] class T {}", E.Declaration) }),
        ("effect handler", { => parseText(Source("try { perform E() } handle (e: E) { resume with 1 }"),
            E.Expression, options: ParserOptions(effects: true)).diagnostics.isEmpty() }),
        ("macro declaration argument", { => clean("@M func f() {}", E.Expression) }),
        ("macro nodes", { => clean("@M[x](a, {b})", E.MacroNodes) }),
        ("quote", { => clean("quote(let $x = $(value))", E.Expression) }),
        ("assembly", { => clean("asm(\"nop\", in(reg) v, options(nomem))", E.Expression) }),
        ("interop", { => clean("foreign { func f(x: Int64): Unit }", E.Declaration) })
    ]
    var failed = 0
    for ((label, check) in cases) {
        try {
            if (!check()) { println("FAIL ${label}"); failed++ }
        } catch (e: Exception) { println("FAIL ${label}: ${e.message}"); failed++ }
    }
    println("tests=${cases.size} failed=${failed}")
    return failed
}
