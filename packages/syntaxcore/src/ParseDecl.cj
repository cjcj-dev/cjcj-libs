package cjsyntax

extend ParserCore {
    func declaration(scope!: K = K.SENTINEL, headerAllowed!: Bool = false,
        importsAllowed!: Bool = false, parent!: Option<DeclModifiers> = None, annotated!: Bool = false): K {
        if (!enter()) { return K.ILLEGAL }
        let m = start(S.Declaration)
        var op = K.AT
        let mods = DeclModifiers()
        mods.annotated = annotated
        if (!annotations(mods: mods)) {
            if (scope == K.FOREIGN && let Some(prefix) <- parent) {
                mods.rows.add(all: prefix.rows)
                mods.read.add(all: prefix.read)
                mods.arkTS = prefix.arkTS
            }
            let inherited = mods.rows.size
            modifiers(mods)
            trailingAnnotations(mods, scope)
            if (localMode()) { modifiers(mods) }
            // Keep a complete macro input opaque even when its prefix is illegal.
            if (mods.rows.size > inherited && k == K.AT && !builtin() && !modalAhead()) {
                let state = Checkpoint(this)
                errorAt(mods.rows[inherited], "expected no modifier before macro call")
                if (macroCall()) {
                    finish()
                    depth--
                    return K.AT
                }
                rollback(state)
            }
            let misplaced = builtin()
            if (misplaced) { error("expected declaration") }
            while (builtin()) { annotation(); modifiers(mods) }
            mods.arkTS = mods.arkTS || hasAnnotation(m, "ArkTS")
            if (!misplaced) { checkModifiers(mods, scope, m) }
            op = k
            let commonDecl = mods.has(K.COMMON)
            if (scope != K.FOREIGN && let Some(outer) <- parent) {
                checkMemberModifiers(m, mods, outer)
            }
            if (!allowedIn(scope, op)) { error("declaration not allowed in this scope") }
            if (op == K.PACKAGE || (op == K.MACRO && peek(1) == K.PACKAGE)) {
                op = K.PACKAGE
                if (!headerAllowed) { error("package header must precede imports and declarations") }
                packageHeader()
            } else if (op == K.IMPORT) {
                if (!importsAllowed) {
                    retag(m, S.Invalid)
                    error("imports must precede declarations")
                }
                importSpec()
            } else if (TokenSpec.contextual(op) && peek(1) == K.LCURL) {
                retag(m, S.Invalid)
                // A contextual modifier can start the next declaration. Leave it
                // for the file loop after an incomplete prefix, unlike 'features'.
                if (op == K.FEATURES || mods.rows.isEmpty() || scope != K.PACKAGE) {
                    error(if (op == K.FEATURES) { "features must appear first in the file" } else { "expected declaration" })
                    bump()
                    tokenGroup()
                }
            } else if (op == K.LET || op == K.VAR || op == K.CONST) {
                retag(m, S.VarDecl)
                variable(scope, mods)
            } else if (op == K.FUNC || op == K.MACRO || op == K.MAIN) {
                retag(m, if (op == K.MAIN) { S.MainDecl } else if (op == K.MACRO) { S.MacroDecl } else { S.FuncDecl })
                bump()
                // The compiler still checks the signature of an illegal local foreign or operator function.
                var foreignRow = -1
                if (scope == K.FUNC && op == K.FUNC) {
                    for (i in mods.rows where input.kind(i) == K.FOREIGN) { foreignRow = i; break }
                    if (mods.read.contains(K.OPERATOR.code) && isName(k)) { error("invalid overloaded operator") }
                }
                let external = scope == K.FOREIGN || mods.has(K.FOREIGN) || foreignRow >= 0
                let intrinsic = hasAnnotation(m, "Intrinsic")
                // A bodyless class or interface method is implicitly abstract.
                let unimplemented = scope == K.INTERFACE || scope == K.CLASS || commonDecl ||
                    (scope == K.SENTINEL && mods.has(K.ABSTRACT))
                if (op != K.MAIN) { functionName() }
                if (op == K.FUNC) {
                    signature(optional: unimplemented || external || intrinsic, external: external, intrinsic: intrinsic,
                        foreignRow: foreignRow)
                } else { signature() }
            } else if (op == K.CLASS || op == K.INTERFACE || op == K.STRUCT || op == K.ENUM || op == K.EXTEND) {
                nominal(m, op, mods)
            } else if (op == K.TYPE) {
                retag(m, S.TypeAlias)
                bump(); name()
                if (k == K.LT) { typeArgs(true) }
                expect(K.ASSIGN)
                parseType()
            } else if (op == K.PROP) { retag(m, S.PropDecl); propertyDecl() }
            else if (op == K.FOREIGN) { retag(m, S.ForeignBlock); foreignBlock(mods) }
            else if (op == K.INIT || op == K.BITNOT) {
                retag(m, if (op == K.INIT) { S.Constructor } else { S.Finalizer })
                if (op == K.INIT) { constructorDeclared(m, parent) }
                eat(K.BITNOT); expect(K.INIT); signature(optional: commonDecl && op == K.INIT, kind: op)
            } else if (op == K.IDENTIFIER && text() == "globalAsm" && peek(1) == K.LPAREN) {
                retag(m, S.GlobalAsm); assembly()
            } else if ((scope == K.CLASS || scope == K.STRUCT || scope == K.SENTINEL) && isName(op) && peek(1) == K.LPAREN) {
                retag(m, S.PrimaryConstructor)
                if (let Some(outer) <- parent && text() == input.raw(outer.name)) { constructorDeclared(m, parent) }
                name(); signature(optional: commonDecl, kind: K.IDENTIFIER)
            } else { error("expected declaration"); bump() }
        }
        finish()
        depth--
        return op
    }

    // Annotations precede modifiers. An annotated declaration may repeat both lists once,
    // except in macro input and foreign blocks. Wasm exports may follow access modifiers.
    private func trailingAnnotations(mods: DeclModifiers, scope: K): Unit {
        if (scope == K.FOREIGN || mods.macroInput) { return }
        let exported = exportAhead(mods)
        if (exported && scope == K.PACKAGE) {
            while (builtin()) { annotation() }
            modifiers(mods)
            mods.annotated = true
        }
        if (!builtin()) { return }
        if (!mods.annotated && !exported && !mods.rows.isEmpty()) {
            errorAt(mods.rows[0], "expected no modifier before annotation")
        }
        while (builtin()) { annotation() }
        modifiers(mods)
    }

    private func exportAhead(mods: DeclModifiers): Bool {
        if (k != K.AT) { return false }
        let word = input.raw(peekIndex(1))
        if (word != "JS" && word != "JSExport") { return false }
        for (i in mods.rows) {
            if (!ModifierRules.access(input.kind(i))) { return false }
        }
        return true
    }

    private func allowedIn(scope: K, op: K): Bool {
        if (scope == K.SENTINEL || op == K.FUNC) { return true }
        if (op == K.LET || op == K.VAR || op == K.CONST) {
            return scope == K.PACKAGE || scope == K.FUNC || scope == K.CLASS || scope == K.STRUCT || scope == K.FOREIGN
        }
        if (op == K.PROP) {
            return scope == K.CLASS || scope == K.STRUCT || scope == K.ENUM || scope == K.INTERFACE || scope == K.EXTEND
        }
        if (op == K.BITNOT) { return scope == K.CLASS }
        if (op == K.INIT || (isName(op) && peek(1) == K.LPAREN && text() != "globalAsm")) {
            return scope == K.CLASS || scope == K.STRUCT
        }
        return scope == K.PACKAGE || (scope == K.FOREIGN && (op == K.CLASS || op == K.INTERFACE || op == K.ENUM))
    }

    private func variable(scope: K, mods: DeclModifiers): Unit {
        let constant = k == K.CONST
        let needsValue = scope == K.PACKAGE && !mods.has(K.FOREIGN) && !mods.has(K.COMMON)
        if (!constant && mods.has(K.CONST)) { error("unexpected const modifier on variable") }
        if (constant && !mods.has(K.STATIC) && (scope == K.CLASS || scope == K.STRUCT)) {
            error("constant member must be static")
        }
        bump()
        pattern(inDecl: true, binding: true)
        let typed = eat(K.COLON)
        if (typed) { parseType() }
        if (eat(K.ASSIGN)) { expr(0) }
        else if (needsValue || constant) { missing(K.ASSIGN, "expected initializer") }
        else if (!typed) { missing(K.ASSIGN, "expected type or initializer") }
    }

    private func functionName(): Unit {
        let op = cursor.combinedKind()
        if (eat(K.LSQUARE)) { expect(K.RSQUARE) }
        else if (eat(K.LPAREN)) { expect(K.RPAREN) }
        else if (op == K.NOT || op == K.BITNOT || OperatorTable.precedence(op) > 0) { expect(op) }
        else { name() }
    }

    func signature(optional!: Bool = false, external!: Bool = false, intrinsic!: Bool = false, kind!: K = K.FUNC,
        foreignRow!: Int64 = -1): Unit {
        let primary = kind == K.IDENTIFIER
        let ctor = primary || kind == K.INIT || kind == K.BITNOT
        if (k == K.LT) { typeArgs(true) }
        parameters(false, primary: primary)
        while (k == K.LPAREN && !nl) {
            error("unexpected additional parameter list")
            parameters(false)
        }
        let typed = eat(K.COLON)
        if (typed) {
            if (ctor) { error("unexpected constructor return type") }
            parseType()
        }
        constraints()
        if (!typed && foreignRow >= 0) { errorAt(foreignRow, "expected return type") }
        if (k == K.LCURL) {
            if (external || intrinsic) { error("unexpected function body") }
            block()
        } else if (!optional) { missing(K.LCURL, "expected function body") }
        else if (!typed && !ctor && !intrinsic && foreignRow < 0) { missing(K.COLON, "expected return type") }
    }

    private func nominal(m: Int64, op: K, mods: DeclModifiers): Unit {
        retag(m, if (op == K.STRUCT) { S.StructDecl } else if (op == K.CLASS) { S.ClassDecl }
            else if (op == K.INTERFACE) { S.InterfaceDecl } else if (op == K.ENUM) { S.EnumDecl } else { S.ExtendDecl })
        bump()
        mods.name = cursor.index
        if (op != K.EXTEND) { name() }
        if (k == K.LT) { typeArgs(true) }
        if (op == K.EXTEND) { parseType() }
        if (k == K.UPPERBOUND) { bounds() }
        constraints()
        members(op, mods)
        if (op == K.CLASS || op == K.STRUCT) { checkConstructor(mods) }
    }
}
