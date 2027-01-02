import cjcj::ast.{ASTKind, FuncParamList, MacroExpandParam}
import cjcj::basic.{DiagCategory, DiagnosticEngine, DiagKindRefactor, SourceManager}
import cjcj::lex.TokenKind as Mod
import cjcj::lex.TokenKindLiteral
import cjcj::option.{GlobalOptions, OutputMode}
import cjcj::parse.{DefKind, GetConflictingModifiers, IsModifierAllowed, Parser, ScopeKind}
import cjsyntax.*
import std.collection.ArrayList
import stdx.syntax.fragmentKind

private func roots(result: ParseResult, level: Int64): String {
    var depth = 0
    var kinds = ""
    var foreignBlock = false
    var directive = false
    for (event in result.events) {
        match (event.kind) {
            case StartNode =>
                if (depth == level) {
                    // The compiler flattens foreign blocks and stores file directives separately.
                    foreignBlock = false
                    directive = false
                    kinds += match (event.node) {
                        case ForeignBlock => foreignBlock = true; ""
                        case Declaration => directive = true; ""
                        case Lambda => "lambda"
                        case FuncDecl => "func"
                        case ClassDecl => "class"
                        case StructDecl => "struct"
                        case InterfaceDecl => "interface"
                        case EnumDecl => "enum"
                        case Parameter => "param"
                        case VarDecl => "var"
                        case Invalid => "invalid"
                        case _ => "?"
                    }
                } else if (directive && depth == level + 1) {
                    kinds += match (event.node) {
                        case Import => "import"
                        case PackageHeader => "package"
                        case Features => "features"
                        case _ => ""
                    }
                } else if (foreignBlock && depth == level + 2) {
                    kinds += match (event.node) {
                        case FuncDecl => "func"
                        case VarDecl => "var"
                        case ClassDecl => "class"
                        case _ => "?"
                    }
                }
                depth++
            case FinishNode => depth--
            case _ => ()
        }
    }
    return kinds
}

private func compare(mode: String, code: String): Bool {
    let diag = DiagnosticEngine()
    let p = Parser(code, diag, SourceManager())
    let opts = GlobalOptions()
    if (mode == "common") { opts.outputMode = OutputMode.CHIR }
    if (mode == "platform") { opts.commonPartCjos.add("common.cjo") }
    p.SetWasmJsInteropEnabled(mode == "wasm").SetCompileOptions(opts)
    var entry = EntryPoint.File
    var scope = MacroScope.Parameters
    var expected = ""
    match (mode) {
        case "fragment" =>
            entry = EntryPoint.Fragment
            let (kind, errors) = fragmentKind(code)
            if (errors != 0 || kind == "invalid") { return false }
            expected = kind
        case "expression" =>
            entry = EntryPoint.Fragment
            if (p.ParseExpr().astKind != ASTKind.LAMBDA_EXPR) { return false }
            expected = "lambda"
        case "params" | "primary" =>
            entry = EntryPoint.MacroNodes
            let call = MacroExpandParam()
            call.invocation.parent = Some(FuncParamList())
            var sk = ScopeKind.TOPLEVEL
            if (mode == "primary") {
                scope = MacroScope.PrimaryParameters
                sk = ScopeKind.PRIMARY_CONSTRUCTOR_BODY_FOR_CLASS
            }
            for (n in p.EnableCustomAnno().ParseNodes(sk, call)) {
                if (n.astKind != ASTKind.FUNC_PARAM) { return false }
                expected += "param"
            }
        case _ =>
            let file = p.ParseTopLevel()
            if (file.feature.isSome()) { expected += "features" }
            if (file.packageSpec.isSome()) { expected += "package" }
            expected += "import" * file.imports.size
            for (n in file.decls) {
                expected += match (n.astKind) {
                    case ASTKind.FUNC_DECL => "func"
                    case ASTKind.VAR_DECL => "var"
                    case ASTKind.CLASS_DECL => "class"
                    case ASTKind.STRUCT_DECL => "struct"
                    case ASTKind.INTERFACE_DECL => "interface"
                    case ASTKind.ENUM_DECL => "enum"
                    case ASTKind.INVALID_DECL => "invalid"
                    case _ => return false
                }
            }
    }
    let result = parseText(Source(code), entry, options: ParserOptions(macroScope: scope,
        compileCommon: mode == "common", compilePlatform: mode == "platform"))
    let actual = roots(result, if (mode == "fragment" || mode == "expression") { 1 } else { 2 })
    let errors = diag.GetCategoryDiagnostic(DiagCategory.PARSE)
    var ok = result.nextInputOrdinal == result.stream.ordinal(result.stream.size - 1) &&
        result.diagnostics.size == Int64(diag.GetErrorCount())
    ok = ok && actual == expected && errors.size == result.diagnostics.size
    let lines = LineMap(result.stream.source)
    let matched = Array<Bool>(result.diagnostics.size, repeat: false)
    for (i in 0..errors.size) {
        let pos = errors[i].GetBegin()
        let message = match (errors[i].rKind) {
            case DiagKindRefactor.parse_expected_no_modifier =>
                if (errors[i].GetErrorMessage().contains("annotation")) { "expected no modifier before annotation" }
                else { "only member parameters may have modifiers" }
            case DiagKindRefactor.parse_expected_decl =>
                if (errors[i].GetErrorMessage().contains("features")) { "features must appear first in the file" }
                else if (errors[i].GetErrorMessage().contains("import")) { "imports must precede declarations" }
                else { "expected declaration" }
            case DiagKindRefactor.parse_cjmp_outdecl_miss_match => "multiplatform member does not match enclosing declaration"
            case DiagKindRefactor.parse_unexpected_anno_on => "unexpected annotation on features"
            case DiagKindRefactor.parse_conflict_modifier => "conflicting modifiers"
            case DiagKindRefactor.parse_duplicate_modifier => "duplicate modifier"
            case DiagKindRefactor.parse_illegal_modifier_in_scope => "modifier not allowed in this scope"
            case DiagKindRefactor.parse_unexpected_cjmp_decl => "multiplatform declarations are disabled"
            case DiagKindRefactor.parse_foreign_func_must_declare_return_type => "expected return type"
            case DiagKindRefactor.parse_foreign_function_with_body => "unexpected function body"
            case DiagKindRefactor.parse_invalid_overloaded_operator => "invalid overloaded operator"
            case DiagKindRefactor.parse_cjmp_in_common_ctor_required => "common type requires a constructor"
            case DiagKindRefactor.parse_expected_character =>
                if (errors[i].GetErrorMessage().contains("<NL>")) { "expected newline or semicolon" } else { "expected ','" }
            case _ => "unknown"
        }
        var found = false
        for (j in 0..matched.size where !matched[j]) {
            let d = result.diagnostics[j]
            if (d.message == message && lines.position(d.span.begin) == (pos.line, pos.column)) {
                matched[j] = true
                found = true
                break
            }
        }
        ok = ok && found
        println("reference ${pos.line}:${pos.column} ${errors[i].GetErrorMessage()}")
    }
    println("${ok} ${mode} ${code} reference=${expected}/${diag.GetErrorCount()} syntax=${actual}/${result.diagnostics.size}")
    return ok
}

// Parse the repeated modifier with the compiler too: its rule tables omit repeats.
private func sameRepeats(code: String): Bool {
    let diag = DiagnosticEngine()
    let p = Parser(code, diag, SourceManager())
    let opts = GlobalOptions()
    opts.commonPartCjos.add("common.cjo")
    opts.enableLocalMode = true
    p.SetCompileOptions(opts)
    let _ = p.ParseTopLevel()
    let expected = ArrayList<(Int64, Int64)>()
    for (d in diag.GetCategoryDiagnostic(DiagCategory.PARSE)) {
        if (let DiagKindRefactor.parse_duplicate_modifier <- d.rKind) {
            let pos = d.GetBegin()
            expected.add((Int64(pos.line), Int64(pos.column)))
        }
    }
    let r = parseText(Source(code), EntryPoint.File, options: ParserOptions(compilePlatform: true))
    let lines = LineMap(r.stream.source)
    var count = 0
    var ok = true
    for (d in r.diagnostics where d.message == "duplicate modifier") {
        let (line, column) = lines.position(d.span.begin)
        var found = false
        for ((l, c) in expected) { found = found || (l == line && c == column) }
        ok = ok && found
        count++
    }
    ok = ok && count == expected.size
    if (!ok) { println("${code} reference repeats=${expected.size} syntax=${count} diagnostics=${r.diagnostics.size}") }
    return ok
}

// Only compare modifier collisions here: bodies, initializers and implementations
// have independent requirements that depend on the particular modifier pair.
private func modifierPairs(mods: Array<Mod>): Int64 {
    let scopes = [(ScopeKind.TOPLEVEL, "", ""), (ScopeKind.CLASS_BODY, "class C { ", " }"),
        (ScopeKind.STRUCT_BODY, "struct C { ", " }"), (ScopeKind.INTERFACE_BODY, "interface I { ", " }"),
        (ScopeKind.ENUM_BODY, "enum E { A; ", " }"), (ScopeKind.EXTEND_BODY, "extend C { ", " }"),
        (ScopeKind.FUNC_BODY, "func outer() { ", " }"),
        (ScopeKind.PRIMARY_CONSTRUCTOR_BODY_FOR_CLASS, "class C { C(", ") {} }"),
        (ScopeKind.PRIMARY_CONSTRUCTOR_BODY_FOR_STRUCT, "struct C { C(", ") {} }")]
    let declarations = [(DefKind.FUNC, "func f() {}"), (DefKind.VARIABLE, "var v: T"),
        (DefKind.CLASS, "class C {}"), (DefKind.INTERFACE, "interface I {}"), (DefKind.STRUCT, "struct S {}"),
        (DefKind.ENUM, "enum E { A }"), (DefKind.PROPERTY, "prop p: T"), (DefKind.CONSTRUCTOR, "init() {}"),
        (DefKind.PRIMARY_CONSTRUCTOR, "C() {}"), (DefKind.TYPE, "type X = T"), (DefKind.MACRO, "macro m() {}"),
        (DefKind.PACKAGE, "package p")]
    var count = 0
    var failed = 0
    var repeats = 0
    var failedRepeats = 0
    for (mod in mods) {
        let word = TokenKindLiteral(mod)
        for (body in ["{}", "{ func f(): Unit; func g(): Unit }"]) {
            if (!sameRepeats("${word} ${word} foreign ${body}")) { failedRepeats++ }
            repeats++
        }
    }
    for ((scope, prefix, suffix) in scopes) {
        // Restrict local repeats to modifiers allowed on the declaration under test.
        let local = if (let ScopeKind.FUNC_BODY <- scope) { true } else { false }
        for ((kind, decl) in declarations) {
            for (mod in mods where !local || IsModifierAllowed(kind, scope, mod)) {
                let word = TokenKindLiteral(mod)
                if (!sameRepeats("${prefix}${word} ${word} ${decl}${suffix}")) { failedRepeats++ }
                repeats++
            }
        }
        for ((kind, decl) in declarations) {
            for (second in mods where IsModifierAllowed(kind, scope, second)) {
                let conflicts = GetConflictingModifiers(kind, scope, second).data
                for (first in mods where first != second && IsModifierAllowed(kind, scope, first)) {
                    let code = prefix + TokenKindLiteral(first) + " " + TokenKindLiteral(second) + " " + decl + suffix
                    let r = parseText(Source(code), EntryPoint.File, options: ParserOptions(compilePlatform: true))
                    var collisions = 0
                    for (d in r.diagnostics where d.message == "conflicting modifiers") { collisions++ }
                    let expected = if (conflicts.contains(first)) { 1 } else { 0 }
                    if (collisions != expected) {
                        println("${code} reference conflicts=${expected} syntax=${collisions}")
                        failed++
                    }
                    count++
                }
            }
        }
    }
    println("modifier pairs=${count} failed=${failed}")
    println("repeated modifiers=${repeats} failed=${failedRepeats}")
    return failed + failedRepeats
}

main(): Int64 {
    let cases = [("params", "public x: T"), ("params", "protected x: T"), ("params", "private x: T"),
        ("params", "internal x: T"), ("params", "mut x: T"), ("params", "inout x: T"), ("params", "public: T"),
        ("primary", "public x: T"), ("primary", "private var x: T"), ("primary", "public let x: T"),
        ("params", "public public x: T"), ("primary", "public public x: T"), ("primary", "public public let x: T"),
        ("primary", "public private public let x: T"), ("params", "x: T; y: U"), ("params", "x: T\ny: U"), ("params", ";x: T;; y: U, z: V,"),
        ("params", "x: T, y: U; z: V"), ("params", "x: T, y: U\nz: V"),
        ("fragment", "@OverflowWrapping { => 1 }"), ("fragment", "@OverflowThrowing { => 1 }"),
        ("fragment", "@OverflowSaturating { => 1 }"), ("fragment", "@OverflowWrapping func f() {}"),
        ("fragment", "class 名 {}"), ("fragment", "func 变量() {}"), ("expression", "@EnsurePreparedToMock { => 1 }"),
        ("file", "let x = 1\nimport a.b"), ("file", "class C {}; public import a.b"), ("file", "import a.b\nlet x = 1"),
        ("common", "private common func f(): Unit"), ("common", "common private func f(): Unit"),
        ("common", "internal common func f(): Unit"), ("platform", "private specific func f() {}"),
        ("platform", "specific private func f() {}"), ("platform", "specific foreign func f(): Unit"),
        ("common", "foreign common func f(): Unit"), ("platform", "foreign specific var x: T"),
        ("common", "private common let x: T"), ("platform", "private specific class C {}"),
        ("platform", "specific private class C {}"), ("platform", "specific foreign var x: T"),
        ("platform", "specific private let x = 1"), ("common", "common foreign func f(): Unit"),
        ("common", "common specific func f() {}"), ("common", "common foreign class C { init() {} }"),
        ("platform", "specific class C { private specific func f() {} }"),
        ("platform", "specific foreign { func f(): Unit }"),
        ("platform", "foreign specific { func f(): Unit }"), ("common", "foreign common { func f(): Unit }"),
        ("platform", "specific foreign { func f(): Unit func g(): Unit }"),
        ("platform", "specific foreign { func f(): Unit; func g(): Unit }"),
        ("platform", "specific foreign { func f(): Unit; var v: T }"),
        ("common", "common foreign { func f(): Unit }"), ("common", "common foreign { class C { init() {} } }"),
        ("platform", "foreign { specific func f(): Unit }"), ("file", "foreign { private func f(): Unit }"),
        ("file", "features { x.y }\npackage a\nimport a.b\nlet x = 1"),
        ("file", "@NonProduct\nfeatures {}\npackage a"), ("file", "features { x.y } package a"),
        ("file", "public features { x.y }"), ("file", "@Deprecated features { x.y }"),
        ("file", "let x = 1\nfeatures { x.y }"), ("file", "package a\nfeatures { x.y }"),
        ("file", "import a.b\nfeatures { x.y }"), ("file", "features { x.y }\nfeatures { x.z }"),
        ("platform", "specific private foreign func f(): Unit"), ("file", "foreign private func f(): Unit"),
        ("file", "foreign const x: T = 1"), ("file", "private public foreign func f(): Unit"),
        ("platform", "specific private foreign { func f(): Unit }"),
        ("file", "public foreign func f(): Unit"), ("file", "foreign internal func f(): Unit"),
        ("file", "protected foreign func f(): Unit"), ("file", "public foreign var v: T"),
        ("file", "foreign private var v: T"), ("file", "class C { private open func f() {} }"),
        ("file", "class C { open internal prop p: T }"), ("file", "class C { const open func f() {} }"),
        ("file", "struct S { mut const func f() {} }"),
        ("platform", "class C { specific func f() {} }"), ("common", "class C { common func f(): Unit }"),
        ("platform", "common class C { init() {}; specific func f() {} }"),
        ("platform", "specific class C { common func f(): Unit }"),
        ("common", "common class C { init() {}; common func f(): Unit }"),
        ("platform", "struct S { public specific var v: T }"), ("platform", "enum E { A; specific func f() {} }"),
        ("common", "interface I { common prop p: T }"), ("platform", "class C { specific init() {} }"),
        ("file", "private private foreign {}"), ("file", "private private private foreign {}"),
        ("file", "foreign foreign {}"), ("platform", "common common foreign {}"),
        ("file", "const const foreign {}"), ("file", "private foreign {}"),
        ("file", "private private foreign { var v: T; var w: T }"),
        ("file", "private private foreign { private func f(): Unit }"),
        ("file", "foreign { private private func f(): Unit }"), ("file", "private public private func f() {}"),
        ("file", "func f() { unsafe const func g() {} }"), ("file", "const const x = 1"), ("file", "private private features { x.y }"),
        ("platform", "common foreign { class C {} }"), ("common", "common foreign { class C {} }"),
        ("platform", "common class C {}"), ("common", "common class C {}"), ("common", "common struct S {}"),
        ("common", "foreign { common class C {} }"), ("common", "common foreign { class C {}; class D { init() {} } }"),
        ("common", "common class C { func f() {} }"), ("common", "common class C { ~init() {} }"),
        ("common", "common class C { static init() {} }"), ("common", "common class C { C() {} }"),
        ("common", "common class C { @M init() {} }"), ("common", "common class C { @Deprecated init() {} }"),
        ("common", "private common class C {}"), ("common", "common interface I {}"),
        ("common", "class C {}"), ("platform", "specific class C {}"), ("platform", "specific foreign { class C {} }"),
        ("platform", "common class C { specific func f() {} }"),
        ("file", "func f() { public\n@Deprecated let g = 1 }"), ("file", "func f() { foreign @Deprecated func g(): Unit }"),
        ("platform", "func f() { specific @Deprecated func g() {} }"), ("file", "func f() { operator @Deprecated func +() {} }"),
        ("file", "func f() { private static @Frozen func g() {} }"), ("file", "func f() { @Frozen public @Deprecated func g() {} }"),
        ("file", "func f() { open func g() {} }"), ("file", "func f() { open + 1 }"), ("file", "func f() { public }"),
        ("file", "func f() { private(); protected.x; common[0]; specific = 1 }"),
        ("file", #"func f() { "${common}" }"#),
        ("file", "func f() { unsafe @OverflowWrapping func g() {} }"),
        ("file", "func f() { unsafe @When[x == \"y\"] func g() {} }"), ("file", "func f() { unsafe @Deprecated unsafe func g() {} }"),
        ("file", "public @Deprecated func g() {}"), ("file", "public\n@Deprecated\nfunc g() {}"),
        ("file", "unsafe public @Deprecated @Frozen func g() {}"), ("file", "private public @Deprecated func g() {}"),
        ("file", "public @Deprecated class C {}"), ("file", "public @Deprecated let x = 1"),
        ("file", "foreign @C func f(): Unit"), ("platform", "specific @Deprecated func g() {}"),
        ("file", "class C { static public @Deprecated func f() {} }"), ("file", "class C { public @Deprecated init() {} }"),
        ("file", "struct S { public @Deprecated func f() {} }"), ("file", "enum E { A; public @Deprecated func f() {} }"),
        ("wasm", "public unsafe @JSExport func g(): Unit {}"), ("wasm", "foreign @JS[\"x\"] func g(): Unit"),
        ("file", "func f() { @Deprecated unsafe func g() {} }"), ("file", "func f() { @Deprecated unsafe @Frozen func g() {} }"),
        ("file", "func f() { @When[x == \"y\"] unsafe func g() {} }"), ("file", "func f() { @OverflowWrapping { => 1 } }"),
        ("file", "func f() { unsafe { 1 } }"), ("file", "@Deprecated public func g() {}"),
        ("file", "@Deprecated public @Frozen func g() {}"), ("file", "@When[x == \"y\"] public func g() {}"),
        ("file", "class C { @Deprecated public @Frozen func f() {} }"), ("file", "foreign { @Deprecated func f(): Unit }"),
        ("wasm", "public @JSExport func g(): Unit {}"), ("wasm", "public @JSExport unsafe @Deprecated func g(): Unit {}"),
        ("wasm", "public @JS[\"x\"] foreign func g(): Unit")]
    var failed = 0
    for ((mode, code) in cases) {
        if (!compare(mode, code)) { failed++ }
    }
    let modifiers = [Mod.CONST, Mod.STATIC, Mod.PUBLIC, Mod.PRIVATE, Mod.INTERNAL, Mod.PROTECTED, Mod.OVERRIDE,
        Mod.REDEF, Mod.ABSTRACT, Mod.SEALED, Mod.OPEN, Mod.FOREIGN, Mod.INOUT, Mod.MUT, Mod.UNSAFE,
        Mod.OPERATOR, Mod.COMMON, Mod.SPECIFIC, Mod.EXCLAVE, Mod.DEMODE]
    for (mod in modifiers) {
        if (!compare("file", "func f() { ${TokenKindLiteral(mod)} @Deprecated func g() {} }")) { failed++ }
    }
    println("comparisons=${cases.size + modifiers.size} failed=${failed}")
    return failed + modifierPairs(modifiers)
}
