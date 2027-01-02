import cjcj::ast.{ASTKind, FuncParamList, MacroExpandParam}
import cjcj::basic.{DiagCategory, DiagnosticEngine, DiagKindRefactor, SourceManager}
import cjcj::option.{GlobalOptions, OutputMode}
import cjcj::parse.{Parser, ScopeKind}
import cjsyntax.*
import stdx.syntax.fragmentKind

private func roots(result: ParseResult, level: Int64): String {
    var depth = 0
    var kinds = ""
    for (event in result.events) {
        match (event.kind) {
            case StartNode =>
                if (depth == level) {
                    kinds += match (event.node) {
                        case Lambda => "lambda"
                        case FuncDecl => "func"
                        case ClassDecl => "class"
                        case Parameter => "param"
                        case VarDecl => "var"
                        case Declaration => "import"
                        case Invalid => "invalid"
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
    p.SetCompileOptions(opts)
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
            expected = "import" * file.imports.size
            for (n in file.decls) {
                expected += match (n.astKind) {
                    case ASTKind.FUNC_DECL => "func"
                    case ASTKind.VAR_DECL => "var"
                    case ASTKind.CLASS_DECL => "class"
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
    if (diag.GetErrorCount() == 0) {
        ok = ok && actual == expected
    } else if (errors.size == 1) {
        let pos = errors[0].GetBegin()
        let message = match (errors[0].rKind) {
            case DiagKindRefactor.parse_expected_no_modifier => "only member parameters may have modifiers"
            case DiagKindRefactor.parse_expected_decl => "imports must precede declarations"
            case DiagKindRefactor.parse_conflict_modifier => "conflicting modifiers"
            case DiagKindRefactor.parse_expected_character => "expected ','"
            case _ => "unknown"
        }
        ok = ok && actual == expected && result.diagnostics[0].message == message &&
            LineMap(result.stream.source).position(result.diagnostics[0].span.begin) == (pos.line, pos.column)
        println("reference ${pos.line}:${pos.column} ${errors[0].GetErrorMessage()}")
    } else { ok = false }
    println("${ok} ${mode} ${code} reference=${expected}/${diag.GetErrorCount()} syntax=${actual}/${result.diagnostics.size}")
    return ok
}

main(): Int64 {
    let cases = [("params", "public x: T"), ("params", "protected x: T"), ("params", "private x: T"),
        ("params", "internal x: T"), ("params", "mut x: T"), ("params", "inout x: T"), ("params", "public: T"),
        ("primary", "public x: T"), ("primary", "private var x: T"), ("primary", "public let x: T"),
        ("params", "x: T; y: U"), ("params", "x: T\ny: U"), ("params", ";x: T;; y: U, z: V,"),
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
        ("platform", "specific class C { private specific func f() {} }")]
    var failed = 0
    for ((mode, code) in cases) {
        if (!compare(mode, code)) { failed++ }
    }
    println("comparisons=${cases.size} failed=${failed}")
    return failed
}
