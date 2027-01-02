import cjsyntax.*
import std.collection.ArrayList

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

private func label(node: SyntaxKind): String {
    match (node) {
        case Root => "root"
        case File => "file"
        case GlobalAsm => "globalAsm"
        case Bounds => "bounds"
        case Constraints => "constraints"
        case TypeParameters => "typeParams"
        case MacroNodes => "nodes"
        case ClassDecl => "class"
        case StructDecl => "struct"
        case InterfaceDecl => "interface"
        case EnumDecl => "enum"
        case ExtendDecl => "extend"
        case MemberList => "members"
        case EnumCase => "case"
        case TypeAlias => "alias"
        case MacroDecl => "macro"
        case FuncDecl => "func"
        case VarDecl => "var"
        case MainDecl => "main"
        case Declaration => "decl"
        case LocalMode => "mode"
        case MacroCall => "invoke"
        case TokenGroup => "group"
        case ForeignBlock => "foreign"
        case PropDecl => "prop"
        case Modifiers => "mods"
        case PrimaryConstructor => "primary"
        case Constructor => "ctor"
        case Parameters => "params"
        case Parameter => "param"
        case Annotation => "annotation"
        case Lambda => "lambda"
        case LambdaParameters => "lambdaParams"
        case Spawn => "spawn"
        case Call => "call"
        case Block => "block"
        case Statement => "stmt"
        case TuplePattern => "tuplePat"
        case ConstPattern => "constPat"
        case WildcardPattern => "wild"
        case VarPattern => "binding"
        case VarOrEnumPattern => "ambiguous"
        case EnumPattern => "enumPat"
        case ExceptTypePattern => "except"
        case CommandTypePattern => "command"
        case TryExpr => "try"
        case CatchClause => "catch"
        case HandleClause => "handle"
        case TypePattern => "typed"
        case Type => "type"
        case TypeArguments => "args"
        case OptionalType => "optional"
        case PrimitiveType => "primitive"
        case RefType => "refType"
        case FunctionType => "fnType"
        case Literal => "literal"
        case Reference => "ref"
        case Member => "member"
        case Binary => "binary"
        case _ => "?"
    }
}

// Compare the full ordered tree, not just token coverage or the presence of a node.
private func nodeTree(r: ParseResult): String {
    let shape = StringBuilder()
    for (e in r.events) {
        match (e.kind) {
            case StartNode => shape.append("(" + label(e.node))
            case FinishNode => shape.append(")")
            case _ => ()
        }
    }
    return shape.toString()
}

private func tree(code: String, entry: E, expected: String, opts!: ParserOptions = ParserOptions()): Bool {
    let r = parseText(Source(code), entry, options: opts)
    let shape = nodeTree(r)
    if (!r.diagnostics.isEmpty() || r.nextInputOrdinal != r.stream.ordinal(r.stream.size - 1) ||
        shape != "(root" + expected + ")") {
        println("${code}: ${shape}, diagnostics=${r.diagnostics.size}")
        return false
    }
    return true
}

private func rejects(code: String, entry: E, opts!: ParserOptions = ParserOptions()): Bool {
    return !parseText(Source(code), entry, options: opts).diagnostics.isEmpty()
}

private func duplicateModifiers(): Bool {
    let r = parseText(Source("public " * 500 + "func f() {}"), E.File)
    println("duplicate modifier diagnostics=${r.diagnostics.size}")
    return r.diagnostics.size == 499
}

private func byteEscapes(): Bool {
    let s = lex(Source(#"b'\u{41}'"#))
    return s.diagnostics.isEmpty() && s.value(0) == "A" && clean(#"b'\u{FF}'"#, E.Expression) &&
        rejects(#"b'\u{100}'"#, E.Expression) && rejects(#"b'\u{041}'"#, E.Expression)
}

private func expansion(code: String, scope: MacroScope, expected: String): Bool {
    tree(code, E.MacroNodes, "(nodes" + expected + ")", opts: ParserOptions(macroScope: scope))
}

private func memberExpansions(): Bool {
    return expansion("init() {}\nlet a: T", MacroScope.ClassBody, "(ctor(params)(block))(var(binding)(type(refType)))") &&
        expansion("S() {}", MacroScope.StructBody, "(primary(params)(block))") &&
        expansion("func f(): T", MacroScope.InterfaceBody, "(func(params)(type(refType)))") &&
        expansion("A | B(T); func f() {}", MacroScope.EnumBody, "(case)(case(type(refType)))(func(params)(block))") &&
        expansion("func f() {}", MacroScope.ExtendBody, "(func(params)(block))") &&
        expansion("func f(): Int64", MacroScope.ForeignBody, "(func(params)(type(primitive)))")
}

private func macroSequences(): Bool {
    return expansion("let a = 1\na + 2", MacroScope.Block, "(var(binding)(literal))(binary(ref)(literal))") &&
        expansion("a + 2", MacroScope.TopLevel, "(binary(ref)(literal))") &&
        expansion("a + 2", MacroScope.ClassBody, "(binary(ref)(literal))") &&
        expansion("x: T, y!: Int64 = 2", MacroScope.Parameters,
            "(param(type(refType)))(param(type(primitive))(literal))") &&
        expansion("a: T, let b: U", MacroScope.PrimaryParameters, "(param(type(refType)))(param(type(refType)))") &&
        expansion("a, b + 2", MacroScope.Arguments, "(ref)(binary(ref)(literal))") &&
        expansion("a; b", MacroScope.Expression, "(ref)(ref)")
}

private func parameterModifiers(): Bool {
    let ordinary = ParserOptions(macroScope: MacroScope.Parameters)
    let primary = ParserOptions(macroScope: MacroScope.PrimaryParameters)
    for (access in ["public", "private", "protected", "internal"]) {
        if (!rejects(access + " x: T", E.MacroNodes, opts: ordinary) ||
            !rejects(access + " x: T", E.MacroNodes, opts: primary) ||
            !expansion(access + ": T", MacroScope.Parameters, "(param(type(refType)))") ||
            !clean("class C { C(" + access + " let x: T) {} }", E.File)) { return false }
    }
    return rejects("mut x: T", E.MacroNodes, opts: ordinary) && rejects("inout x: T", E.Parameter) &&
        rejects("func f(public x: T) {}", E.File) && rejects("public var x: T", E.MacroNodes, opts: ordinary) &&
        rejects("private public let x: T", E.MacroNodes, opts: primary) &&
        rejects("mut var x: T", E.MacroNodes, opts: primary) &&
        expansion("public var x: T", MacroScope.PrimaryParameters, "(param(type(refType)))")
}

private func parameterSeparators(): Bool {
    let param = "(param(type(refType)))"
    let opts = ParserOptions(macroScope: MacroScope.Parameters)
    return expansion("x: T; y: U", MacroScope.Parameters, param * 2) &&
        expansion("x: T\ny: U", MacroScope.Parameters, param * 2) &&
        expansion(";x: T;; y: U, z: V,", MacroScope.Parameters, param * 3) &&
        expansion("x: T; public let y: U", MacroScope.PrimaryParameters, param * 2) &&
        rejects("x: T, y: U; z: V", E.MacroNodes, opts: opts) &&
        rejects("x: T, y: U\nz: V", E.MacroNodes, opts: opts) &&
        rejects("x!: T; y: U", E.MacroNodes, opts: opts) && rejects("func f(x: T; y: U) {}", E.File)
}

private func structuredExpansion(): Bool {
    let tokens = [Token(T.LET, "let"), Token(T.IDENTIFIER, "a"), Token(T.ASSIGN, "="),
        Token(T.INTEGER_LITERAL, "1"), Token(T.NL, "\n"), Token(T.IDENTIFIER, "a")]
    let r = parseTokens(tokens, E.MacroNodes, options: ParserOptions(macroScope: MacroScope.Block))
    var nodes = ""
    for (e in r.events) {
        if (let EventKind.StartNode <- e.kind) { nodes += label(e.node) + " " }
    }
    return r.nextInputOrdinal == tokens.size && r.diagnostics.isEmpty() && nodes == "root nodes var binding literal ref "
}

private func invalidExpansions(): Bool {
    for ((code, scope) in [("let a = 1 let b = 2", MacroScope.TopLevel), ("let = 1", MacroScope.Block),
        ("a b", MacroScope.Block), ("x: T y: T", MacroScope.Parameters), ("a!: T, b: T", MacroScope.Parameters),
        ("let x: T", MacroScope.Parameters), ("let x: T, y: T", MacroScope.PrimaryParameters),
        ("a\nb", MacroScope.Arguments), ("a, b", MacroScope.Expression), ("init()", MacroScope.ClassBody),
        ("func f(): T", MacroScope.StructBody), ("let a = 2", MacroScope.InterfaceBody),
        ("main() {}", MacroScope.EnumBody), ("class C {}", MacroScope.ExtendBody)]) {
        if (!rejects(code, E.MacroNodes, opts: ParserOptions(macroScope: scope))) { println("accepted ${code}"); return false }
    }
    return true
}

private func fragmentDeclarations(): Bool {
    return tree(";struct S {}\ninterface I {}; enum E { A }\nextend S {}", E.Fragment,
        "(struct(members))(interface(members))(enum(members(case)))(extend(type(refType))(members))") &&
        tree("let x = 0; var y = 1; const z = 2\nx + y", E.Fragment,
            "(var(binding)(literal))(var(binding)(literal))(var(binding)(literal))(binary(ref)(ref))") &&
        tree("type 别 = Int64; prop p: T; macro M(x: Tokens) {}; main() {}", E.Fragment,
            "(alias(type(primitive)))(prop(type(refType)))(macro(params(param(type(refType))))(block))(main(params)(block))")
}

private func annotatedLambdas(): Bool {
    let lambda = "(lambda(annotation)(lambdaParams)(stmt(literal)))"
    for (anno in ["@OverflowWrapping", "@OverflowSaturating", "@OverflowThrowing", "@EnsurePreparedToMock"]) {
        if (!tree(anno + " { => 1 }", E.Fragment, lambda) || !tree(anno + " { => 1 }", E.Expression, lambda) ||
            !expansion(anno + " { => 1 }", MacroScope.Block, lambda)) { return false }
    }
    let closure = "(lambda(annotation)(stmt(literal)))"
    return tree("@OverflowWrapping func f() {}", E.Fragment, "(func(annotation)(params)(block))") &&
        tree("f @OverflowWrapping { 1 }", E.Fragment, "(call(ref)${closure})") &&
        tree("spawn @OverflowWrapping { 1 }", E.Fragment, "(spawn${closure})") &&
        tree("@OverflowWrapping { => 1 }", E.Statement, "(stmt${lambda})") &&
        rejects("@OverflowWrapping a + b", E.Fragment) && rejects("@Deprecated { => 1 }", E.Fragment) &&
        rejects("@OverflowWrapping { 1 }", E.Fragment)
}

private func importOrder(): Bool {
    let late = parseText(Source("let x = 1\nimport a.b\nfunc f() {}"), E.File)
    return late.diagnostics.size == 1 && late.diagnostics[0].span.begin == 10 &&
        late.nextInputOrdinal == late.stream.ordinal(late.stream.size - 1) &&
        rejects("let x = 1\nimport a.b", E.File) && rejects("class A {}; public import a.b", E.File) &&
        rejects("@M()\nimport a.b", E.File) && clean("macro package p\nimport a.b", E.File) &&
        clean("package p\npublic import a.b; import c.d\nlet x = 1", E.File)
}

private func fragmentKinds(): Bool {
    return tree("?Array<Int64>", E.Fragment, "(optional(refType(args(type(primitive)))))") &&
        tree("(T) -> U", E.Fragment, "(type(fnType(type(refType))(type(refType))))") &&
        tree("a < b; c + d", E.Fragment, "(binary(ref)(ref))(binary(ref)(ref))") &&
        tree("_: T", E.Fragment, "(typed(wild)(type(refType)))") &&
        tree("a, E.None; Some(x)\n_", E.Fragment, "(ambiguous)(enumPat(member(ref)))(enumPat(ref)(ambiguous))(wild)",
            opts: ParserOptions(fragmentKind: FragmentKind.Pattern)) &&
        tree("T", E.Fragment, "(type(refType))", opts: ParserOptions(fragmentKind: FragmentKind.Type)) &&
        tree("T", E.Fragment, "(ref)", opts: ParserOptions(fragmentKind: FragmentKind.Expression))
}

private func handlerPatterns(): Bool {
    return tree("try {} catch (x: E | F) { x } catch (_) { 0 }", E.Expression,
        "(try(block)(catch(except(binding)(type(refType))(type(refType)))(block(stmt(ref))))" +
        "(catch(wild)(block(stmt(literal)))))") &&
        tree("try {} handle (_: E) {}", E.Expression, "(try(block)(handle(command(wild)(type(refType)))(block)))",
            opts: ParserOptions(effects: true)) && rejects("try {} catch (e) { e }", E.Expression) &&
        rejects("try {} handle (_) {}", E.Expression, opts: ParserOptions(effects: true))
}

private func multiPlatform(): Bool {
    for (opts in [ParserOptions(compileCommon: true), ParserOptions(compilePlatform: true)]) {
        if (!tree("common func f(): T", E.Fragment, "(func(mods)(params)(type(refType)))", opts: opts) ||
            !tree("specific func f() {}", E.Fragment, "(func(mods)(params)(block))", opts: opts) ||
            !tree("platform func f() {}", E.Fragment, "(func(mods)(params)(block))", opts: opts) ||
            !rejects("common specific func f() {}", E.File, opts: opts) ||
            !rejects("common func f()", E.File, opts: opts) || !rejects("specific func f(): T", E.File, opts: opts)) {
            return false
        }
    }
    return rejects("platform func f() {}", E.File) && clean("let platform = 1", E.File)
}

private func multiPlatformConflicts(): Bool {
    let opts = ParserOptions(compileCommon: true)
    for (mod in ["common", "specific", "platform"]) {
        for (decl in ["func f() {}", "let x = 1", "class C {}", "struct S {}", "interface I {}", "enum E { A }"]) {
            let reverseConflict = mod == "common" || !decl.startsWith("func")
            if (!rejects("private ${mod} ${decl}", E.File, opts: opts) ||
                rejects("${mod} private ${decl}", E.File, opts: opts) != reverseConflict) { return false }
        }
        if (!rejects("foreign ${mod} var v: T", E.File, opts: opts) ||
            !rejects("${mod} foreign let v: T", E.File, opts: opts) ||
            rejects("specific class C { private ${mod} func f() {} }", E.File, opts: opts)) { return false }
    }
    return rejects("foreign common func f(): Unit", E.File, opts: opts) &&
        rejects("platform common func f() {}", E.File, opts: opts) &&
        !rejects("specific foreign func f(): Unit", E.File, opts: opts) &&
        !rejects("internal common func f(): Unit", E.File, opts: opts)
}

private func multiPlatformMembers(): Bool {
    for (opts in [ParserOptions(compileCommon: true), ParserOptions(compilePlatform: true)]) {
        for (mod in ["specific", "platform", "common"]) {
            let member = "${mod} func f() {}"
            if (!rejects("class C { ${member} }", E.File, opts: opts) ||
                rejects("common class C { init() {}; ${member} }", E.File, opts: opts) != (mod != "common") ||
                rejects("specific struct S { ${member} }", E.File, opts: opts) ||
                rejects("platform enum E { A; ${member} }", E.File, opts: opts)) { return false }
        }
    }
    return true
}

private func foreignModifiers(): Bool {
    let opts = ParserOptions(compilePlatform: true)
    for (access in ["public", "private", "internal", "protected"]) {
        if (!rejects("${access} foreign func f(): Unit", E.File) ||
            !rejects("foreign ${access} func f(): Unit", E.File) ||
            rejects("${access} foreign var x: T", E.File) != (access == "public")) { return false }
    }
    return rejects("specific private foreign func f(): Unit", E.File, opts: opts) &&
        rejects("foreign const x: T = 1", E.File) && rejects("const foreign func f(): T", E.File)
}

private func foreignBlocks(): Bool {
    let opts = ParserOptions(compilePlatform: true)
    return !rejects("specific foreign { func f(): Unit; func g(): Unit }", E.File, opts: opts) &&
        !rejects("common foreign { class C { init() {} } }", E.File, opts: opts) &&
        rejects("common foreign { func f(): Unit }", E.File, opts: opts) &&
        rejects("specific foreign { func f(): Unit; var v: T }", E.File, opts: opts) &&
        rejects("foreign { private func f(): Unit }", E.File)
}

private func repeatedModifiers(): Bool {
    for ((code, count) in [("private private foreign {}", 1), ("private private private foreign {}", 2),
        ("foreign foreign {}", 1), ("const const foreign {}", 1), ("private foreign {}", 0),
        ("private private foreign { var v: T; var w: T }", 1), ("static static func f() {}", 1),
        ("foreign { private private var v: T }", 1), ("const const x = 1", 1)]) {
        var repeats = 0
        for (d in parseText(Source(code), E.File).diagnostics where d.message == "duplicate modifier") { repeats++ }
        if (repeats != count) { return false }
    }
    return true
}

private func annotationOrder(): Bool {
    let message = "expected no modifier before annotation"
    for ((code, at) in [("func f() { public @Deprecated func g() {} }", 11), ("func f() { const @Deprecated func g() {} }", 11),
        ("func f() { private static @Frozen func g() {} }", 11), ("func f() { public\n@Deprecated let g = 1 }", 11),
        ("func f() { unsafe @Deprecated func g() {} }", 11), ("public @Deprecated func g() {}", 0),
        ("public static @Frozen func g() {}", 0), ("class C { public @Deprecated func f() {} }", 10),
        ("interface I { static @Deprecated func f(): T }", 14), ("extend T { public @Deprecated func f() {} }", 11),
        ("func f() { unsafe @When[x == \"y\"] func g() {} }", 11), ("public unsafe @JSExport func g() {}", 0),
        ("@!Frozen public @Deprecated func g() {}", 9)]) {
        var found = 0
        for (d in parseText(Source(code), E.File).diagnostics where d.message == message && d.span.begin == at) { found++ }
        if (found != 1) { return false }
    }
    // Macro input and foreign block members have one annotation list. Other declarations have two.
    for (code in ["@M public @Deprecated func g() {}", "@Deprecated @M public @Frozen func g() {}",
        "func f() { @M unsafe @Deprecated func g() {} }", "foreign { unsafe @Deprecated func f(): Unit }",
        "foreign { @C unsafe @Deprecated func f(): Unit }", "@Deprecated public @Frozen unsafe @Intrinsic func g(): T"]) {
        if (!rejects(code, E.File)) { return false }
    }
    return clean("func f() { @Deprecated unsafe func g() {} }", E.File) && clean("@Deprecated public @Frozen func g() {}", E.File) &&
        clean("func f() { @Deprecated unsafe @Frozen func g() {} }", E.File) && clean("@OverflowWrapping { => 1 }", E.Fragment) &&
        clean("func f() { @OverflowWrapping { => 1 } }", E.File) && clean("@When[x == \"y\"] public func g() {}", E.File) &&
        clean("@M @Deprecated public func g() {}", E.File) && clean("public @JSExport func g() {}", E.File) &&
        clean("foreign { @Deprecated func f(): Unit }", E.File) && clean("@M public @Deprecated func g() {}", E.MacroNodes)
}

private func contextualStatements(): Bool {
    for (word in ["public", "private", "protected", "internal", "open", "override", "redef", "abstract", "sealed",
        "common", "specific"]) {
        if (!clean("func f() { ${word} + 1; ${word}(); ${word}.x; ${word} }", E.File)) { return false }
    }
    return clean("public", E.Statement) && clean(#""${common}""#, E.Expression) && clean("func f() { unsafe { 1 } }", E.File)
}

private func commonConstructors(): Bool {
    for (opts in [ParserOptions(compileCommon: true), ParserOptions(compilePlatform: true)]) {
        for (kind in ["class", "struct"]) {
            if (!rejects("common ${kind} C {}", E.File, opts: opts) ||
                !rejects("common ${kind} C { func f() {} }", E.File, opts: opts) ||
                !rejects("common ${kind} C { @M init() {} }", E.File, opts: opts) ||
                !rejects("common ${kind} C { D() {} }", E.File, opts: opts) ||
                rejects("common ${kind} C { init() {} }", E.File, opts: opts) ||
                rejects("common ${kind} C { C() {} }", E.File, opts: opts) ||
                rejects("specific ${kind} C {}", E.File, opts: opts) ||
                rejects("${kind} C {}", E.File, opts: opts)) { return false }
        }
        if (!rejects("common foreign { class C {} }", E.File, opts: opts) ||
            !rejects("common class C { ~init() {} }", E.File, opts: opts) ||
            rejects("common foreign {}", E.File, opts: opts) ||
            rejects("common interface I {}", E.File, opts: opts)) { return false }
    }
    return true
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

private func splitOperatorFile(code: String): ParseResult {
    let stream = lex(Source(code))
    let tokens = ArrayList<Token>()
    // Leave gaps only in the origins, as in a caller's whitespace-free token stream.
    for (i in 0..stream.size where stream.kind(i) != T.WHITESPACE) {
        let t = stream.token(i)
        if (t.kind == T.RSHIFT || t.kind == T.GE || t.kind == T.RSHIFT_ASSIGN) {
            for (j in 0..t.raw.size) {
                let pos = t.origin.begin + j
                tokens.add(Token(if (t.raw[j] == b'>') { T.GT } else { T.ASSIGN }, t.raw[j..j + 1],
                    origin: Span(t.origin.fileID, pos, pos + 1)))
            }
        } else { tokens.add(Token(t.kind, t.raw, origin: t.origin)) }
    }
    return parseTokens(tokens.toArray(), E.File)
}

private func splitOperatorName(code: String, second: T): Bool {
    let r = splitOperatorFile(code)
    if (!r.diagnostics.isEmpty() || r.nextInputOrdinal != r.stream.size - 1) { return false }
    let expected = [T.GT, second, T.LPAREN]
    var depth = 0
    var row = -1
    var seen = 0
    for (e in r.events) {
        if (depth == 0) {
            if (let SyntaxKind.FuncDecl <- e.node) { depth = 1 }
            continue
        }
        match (e.kind) {
            case StartNode => depth++
            case FinishNode => depth--
            case EventKind.Token where row >= 0 =>
                if (e.index != row + seen || e.tokenKind != expected[seen]) { return false }
                if (e.tokenKind == T.LPAREN) { return true }
                if (depth != 1) { return false }
                seen++
            case EventKind.Token where e.tokenKind == T.FUNC => row = e.index + 1
            case _ => ()
        }
    }
    return false
}

private func invalidOperatorNames(): Bool {
    for (op in ["> =", "> >", ">>="]) {
        let code = "class C { public operator func ${op}(rhs: Int64): Int64 { rhs } }"
        if (!rejects(code, E.File) || splitOperatorFile(code).diagnostics.isEmpty()) { return false }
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
        if (let SyntaxKind.FuncDecl <- e.node) { recovered = true }
    }
    return missing && error && recovered && r.diagnostics[0].span.begin == 4 && r.diagnostics[0].span.fileID == 7
}

private func assemblyLookahead(): Bool {
    for ((tail, assembly, malformed) in [
        ("sym + 1)", false, false), ("options)", false, false), ("out = 1)", false, false),
        ("\"b\", lateout)", false, false), ("sym value)", true, false),
        ("arg = in(reg) v)", true, false), ("options(nomem))", true, false),
        ("in(reg))", true, true), ("options(", true, true)
    ]) {
        let code = "asm(\"a\", " + tail
        let parsed = parseText(Source(code), E.Expression)
        let tokens = Array<Token>(parsed.stream.size, {i => parsed.stream.token(i)})
        for (r in [parsed, parseTokens(tokens, E.Expression)]) {
            let correct = match (r.events[1].node) {
                case SyntaxKind.Call => !assembly
                case SyntaxKind.InlineAsm => assembly
                case _ => false
            }
            if (!correct || (r.diagnostics.size > 0) != malformed) {
                println("${code}: ${nodeTree(r)}, diagnostics=${r.diagnostics.size}")
                return false
            }
        }
    }
    return true
}

private func recoveredFile(code: String, expected: String, errors: Array<String>, missing!: Array<T> = []): Bool {
    let parsed = parseText(Source(code), E.File)
    let tokens = Array<Token>(parsed.stream.size, {i => parsed.stream.token(i)})
    for (r in [parsed, parseTokens(tokens, E.File)]) {
        let shape = nodeTree(r)
        if (shape != "(root(file" + expected + "))" || r.diagnostics.size != errors.size) {
            println("${code}: ${shape}, diagnostics=${r.diagnostics.size}")
            return false
        }
        for (i in 0..errors.size where r.diagnostics[i].message != errors[i]) { return false }
        // These fixtures have no split operators. Recovery must retain every row exactly once.
        var row = 0
        var absent = 0
        for (e in r.events) {
            if (let EventKind.Token <- e.kind) {
                if (e.index != row) { return false }
                row++
            } else if (let EventKind.Missing <- e.kind) {
                if (absent >= missing.size || e.tokenKind != missing[absent]) { return false }
                absent++
            }
        }
        if (absent != missing.size || row != r.stream.size - 1 || r.nextInputOrdinal != r.stream.ordinal(row)) {
            return false
        }
    }
    return true
}

private func localFunctions(): Bool {
    let stmt = "(stmt(func(mode)(params)(block)))"
    return recoveredFile("func outer() { @ local? func a() {}\n@ ~local func b() {} }",
        "(func(params)(block" + stmt + stmt + "))", [])
}

private func nestedEnum(): Bool {
    return recoveredFile("main() { enum E { A | B } }", "(main(params)(block(stmt(enum(members(case)(case))))))",
        ["declaration not allowed in this scope"])
}

private func modifiedMacro(): Bool {
    let call = "@Pass(func first(): Unit)"
    let shape = "(decl(mods)(invoke(group(group))))"
    let errors = ["expected no modifier before macro call"]
    return recoveredFile("public " + call, shape, errors) && recoveredFile("foreign " + call, shape, errors) &&
        recoveredFile("foreign { unsafe " + call + " }", "(foreign(members" + shape + "))", errors) &&
        recoveredFile(call, "(decl(invoke(group(group))))", []) && clean("@Deprecated public func f() {}", E.File)
}

private func scopedConflicts(): Bool {
    return ModifierRules.conflict(T.STATIC, T.OVERRIDE, T.FUNC) &&
        ModifierRules.conflict(T.STATIC, T.OVERRIDE, T.FUNC, T.CLASS) &&
        !ModifierRules.conflict(T.STATIC, T.OVERRIDE, T.FUNC, T.STRUCT) &&
        !ModifierRules.conflict(T.OPEN, T.PRIVATE, T.FUNC) &&
        ModifierRules.conflict(T.OPEN, T.PRIVATE, T.FUNC, T.CLASS)
}

private func classHeaderRecovery(): Bool {
    let cls = "(class(bounds(type(refType)))(members"
    let method = "(func(params)(type(primitive))(block))"
    let after = "\nfunc after(): Unit {}"
    for (header in ["class C <: A, B", "class C <: A B", "class C <: A,\nB, C"]) {
        if (!recoveredFile(header + after, cls + "))" + method, ["expected '{'"], missing: [T.LCURL]) ||
            !recoveredFile(header + " { func f(): Unit {} }" + after, cls + method + "))" + method,
                ["expected '{'"]) ||
            !recoveredFile(header + " {", cls + "))", ["expected '{'", "expected '}'"], missing: [T.RCURL])) {
            return false
        }
    }
    return recoveredFile("class C\npublic func f() {}", "(class(members))(func(mods)(params)(block))",
        ["expected '{'"], missing: [T.LCURL]) &&
        recoveredFile("class C\nglobalAsm(\"nop\")", "(class(members))(globalAsm)", ["expected '{'"], missing: [T.LCURL])
}

private func memberAfterEllipsis(member: String, expected: String): Bool {
    let header = "class H {\nfunc f(x: Int64, ..."
    let prefix = "(class(members(func(params(param(type(primitive)))(param)))"
    for (sep in ["\n", " "]) {
        if (!recoveredFile(header + sep + member + "\n}", prefix + expected + "))",
            ["expected ')'", "expected return type"], missing: [T.RPAREN, T.COLON])) { return false }
    }
    return true
}

private func ellipsisRecovery(): Bool {
    let methods = "(func(params(param(type(primitive))))(type(primitive)))(func(params)(type(primitive))(block))"
    return recoveredFile("class H {\nfunc f(...x: Int64): Unit\nfunc after(): Unit {}\n}",
        "(class(members" + methods + "))", ["expected ')'"]) &&
        recoveredFile("func f(...x: Int64, y: Int64): Unit {}",
            "(func(params(param(type(primitive)))(param(type(primitive))))(type(primitive))(block))", ["expected ')'"]) &&
        recoveredFile("func f(...public: Int64) {}", "(func(params(param(type(primitive))))(block))", ["expected ')'"]) &&
        clean("foreign { func f(x: Int64, ...): Unit }", E.File)
}

private func constraintRecovery(): Bool {
    let expected = "(func(typeParams)(params)(type(primitive))(constraints" + "(bounds(type(primitive)))" * 4 + ")(block))"
    return recoveredFile("func f<T>(): Unit where This <: Int64, T <: Int64, Unit <: Int64, T <: Int64 {}",
        expected, ["expected identifier", "expected identifier"], missing: [T.IDENTIFIER, T.IDENTIFIER]) &&
        recoveredFile("func f<T>(): Unit where `This` <: Int64, T <: Int64, `Unit` <: Int64, T <: Int64 {}",
            expected, [])
}

main(): Int64 {
    let shift = "class C { public operator func >>(rhs: Int64): Int64 { rhs } }"
    let comparison = "struct S { public operator func >=(rhs: S): Bool { true } }"
    let cases: Array<(String, () -> Bool)> = [
        ("parameter modifiers", parameterModifiers), ("parameter separators", parameterSeparators),
        ("macro parameter after ellipsis", { => expansion("...\ny: U", MacroScope.Parameters,
            "(param)(param(type(refType)))") }),
        ("annotated lambdas", annotatedLambdas), ("import order", importOrder),
        ("private common function", { => rejects("private common func f(): Unit", E.File,
            opts: ParserOptions(compileCommon: true)) }), ("multiplatform conflicts", multiPlatformConflicts),
        ("macro declaration error", { => rejects("let = 1", E.MacroNodes) }),
        ("macro declaration tree", { => tree("let x = 1; func f() {}", E.MacroNodes,
            "(nodes(var(binding)(literal))(func(params)(block)))") }),
        ("fragment class", { => tree("class 名 {}", E.Fragment, "(class(members))") }),
        ("fragment function", { => tree("func 变量() {}", E.Fragment, "(func(params)(block))") }),
        ("declaration separator", { => rejects("let a = 1 let b = 2", E.File) }),
        ("package order", { => rejects("import a.b\npackage c", E.File) && rejects("package a\npackage b", E.File) &&
            rejects("let x = 0\npublic package b", E.File) }),
        ("main body", { => rejects("main()", E.File) }),
        ("function body", { => rejects("func f(): Unit", E.File) }),
        ("unit pattern", { => tree("()", E.Pattern, "(constPat(literal))") }),
        ("qualified pattern", { => tree("E.None", E.Pattern, "(enumPat(member(ref)))") }),
        ("generic pattern", { => tree("pkg.Enum<T>.Case(x)", E.Pattern,
            "(enumPat(member(member(ref)(args(type(refType)))))(ambiguous))") }),
        ("byte escapes", byteEscapes),
        ("disabled multiplatform", { => rejects("common func f(): Unit", E.File) &&
            rejects("specific func f() {}", E.File) }),
        ("duplicate modifiers", duplicateModifiers),
        ("member expansions", memberExpansions), ("expansion sequences", macroSequences),
        ("structured expansion", structuredExpansion),
        ("invalid expansions", invalidExpansions), ("fragment declarations", fragmentDeclarations),
        ("fragment kinds", fragmentKinds), ("handler patterns", handlerPatterns), ("multiplatform", multiPlatform),
        ("pattern bindings", { => tree("(a, x: T, _)", E.Pattern,
            "(tuplePat(ambiguous)(typed(binding)(type(refType)))(wild))") &&
            tree("let (a, Some(b)) = v", E.Declaration, "(var(tuplePat(binding)(enumPat(ref)(binding)))(ref))") }),
        ("invalid patterns", { => rejects("E.None<T>", E.Pattern) && rejects("p<T>.E.Case", E.Pattern) &&
            rejects("Some()", E.Pattern) && rejects("(x)", E.Pattern) }),
        ("body contexts", { => clean("interface I { func f(): T }\nabstract class A { func f(): T }", E.File) &&
            clean("class C { func f(): Unit }", E.File) && rejects("class C { func f() }", E.File) &&
            clean("foreign func f(): Unit", E.File) && rejects("foreign func f(): Unit {}", E.File) &&
            rejects("func f() { func g() }", E.File) && rejects("struct S { func f(): T }", E.File) &&
            rejects("class A { func f() {} func g() {} }", E.File) }),
        ("power", { => association("**", true) }), ("coalescing", { => association("??", true) }),
        ("subtraction", { => association("-", false) }), ("split views", splitViews), ("fragment counts", fragments),
        ("identifier ranges", identifiers), ("backtick package", backticks), ("literal holes", strings),
        ("unicode escapes", escapes), ("delimiter width", rawWidth), ("lossless trivia", trivia),
        ("positions", positions), ("local modes", modal), ("structured tokens", structured),
        ("adjacent macro operators", joinedOperators), ("imported holes", importedHoles),
        ("split operator func >>", { => splitOperatorName(shift, T.GT) }),
        ("split operator func >=", { => splitOperatorName(comparison, T.ASSIGN) }),
        ("operator names from text", { => clean(shift, E.File) && clean(comparison, E.File) }),
        ("invalid operator names", invalidOperatorNames),
        ("macro parameter", macroParam), ("recovery", recovery),
        ("class header recovery", classHeaderRecovery), ("ellipsis recovery", ellipsisRecovery),
        ("modified method after ellipsis", { => memberAfterEllipsis("public func after(): Unit {}",
            "(func(mods)(params)(type(primitive))(block))") }),
        ("primary constructor after ellipsis", { => memberAfterEllipsis("H() {}", "(primary(params)(block))") }),
        ("constraint recovery", constraintRecovery),
        ("nested generics", { => clean("Array<Array<Int64>>", E.Type) }),
        ("generic rollback", { => clean("a < b ?? c", E.Expression) && clean("a < (b >> c)", E.Expression) }),
        ("hex float", numbers), ("malformed tokens", malformedTokens), ("malformed expressions", malformedExpressions),
        ("malformed declarations", malformedDeclarations),
        ("invalid package modifier", { => !parseText(Source("private package hidden"), E.File).diagnostics.isEmpty() }),
        ("modifiers", { => clean("static mut prop p: Int64", E.Declaration) &&
            !parseText(Source("static mut func f() {}"), E.Declaration).diagnostics.isEmpty() }),
        ("imports", { => clean("features { x.y }\npackage a::b\nimport a::d.{Foo as F, Bar}", E.File) }),
        ("features position", { => rejects("let x = 1\nfeatures { x.y }", E.File) &&
            rejects("package a\nfeatures { x.y }", E.File) && rejects("import a.b\nfeatures { x.y }", E.File) &&
            rejects("features { x.y }\nfeatures { x.z }", E.File) && rejects("features { x.y }", E.Declaration) }),
        ("multiplatform members", multiPlatformMembers), ("foreign modifiers", foreignModifiers),
        ("foreign blocks", foreignBlocks), ("repeated modifiers", repeatedModifiers),
        ("annotation order", annotationOrder), ("contextual statements", contextualStatements),
        ("common constructors", commonConstructors),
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
        ("assembly lookahead", { => assemblyLookahead() }),
        ("local function modes", localFunctions), ("nested enum recovery", nestedEnum),
        ("modified macro recovery", modifiedMacro),
        ("scoped conflicts", scopedConflicts),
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
