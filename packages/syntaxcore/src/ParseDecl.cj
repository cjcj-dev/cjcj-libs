package cjsyntax

extend ParserCore {
    func declaration(scope!: K = K.SENTINEL): Unit {
        if (!enter()) { return }
        let m = start(S.Declaration)
        if (!annotations()) {
            let first = cursor.index
            modifiers(scope: scope)
            if (localMode()) { modifiers(scope: scope) }
            while (builtin()) { annotation(); modifiers(scope: scope) }
            let op = k
            if (op == K.PACKAGE || (op == K.MACRO && peek(1) == K.PACKAGE)) { packageHeader() }
            else if (op == K.IMPORT) { importSpec() }
            else if (op == K.FEATURES && peek(1) == K.LCURL) { featureSet() }
            else if (op == K.LET || op == K.VAR || op == K.CONST) {
                retag(m, S.Variable)
                variable(scope, first)
            } else if (op == K.FUNC || op == K.MACRO || op == K.MAIN) {
                retag(m, if (op == K.MAIN) { S.Main } else if (op == K.MACRO) { S.MacroDecl } else { S.Function })
                bump()
                if (op != K.MAIN) { functionName() }
                signature()
            } else if (op == K.CLASS || op == K.INTERFACE || op == K.STRUCT || op == K.ENUM || op == K.EXTEND) {
                nominal(m, op)
            } else if (op == K.TYPE) {
                retag(m, S.TypeAlias)
                bump(); name()
                if (k == K.LT) { typeArgs(true) }
                expect(K.ASSIGN)
                parseType()
            } else if (op == K.PROP) { retag(m, S.Property); propertyDecl() }
            else if (op == K.FOREIGN) { retag(m, S.ForeignBlock); foreignBlock() }
            else if (op == K.INIT || op == K.BITNOT) {
                retag(m, if (op == K.INIT) { S.Constructor } else { S.Finalizer })
                eat(K.BITNOT); expect(K.INIT); signature()
            } else if (op == K.IDENTIFIER && text() == "globalAsm" && peek(1) == K.LPAREN) {
                retag(m, S.GlobalAsm); assembly()
            } else if ((scope == K.CLASS || scope == K.STRUCT || scope == K.SENTINEL) && isName(op) && peek(1) == K.LPAREN) {
                retag(m, S.PrimaryConstructor); name(); signature()
            } else { error("expected declaration"); bump() }
        }
        finish()
        depth--
    }

    private func variable(scope: K, first: Int64): Unit {
        let constant = k == K.CONST
        var isStatic = false
        var needsValue = scope == K.PACKAGE
        for (i in first..cursor.index) {
            let mod = input.kind(i)
            if (mod == K.STATIC) { isStatic = true }
            if (mod == K.FOREIGN || mod == K.COMMON) { needsValue = false }
        }
        if (scope == K.INTERFACE) { error("unexpected variable in interface") }
        if (constant && !isStatic && (scope == K.CLASS || scope == K.STRUCT)) {
            error("constant member must be static")
        }
        bump()
        let typed = pattern()
        if (eat(K.ASSIGN)) { expr(0) }
        else if (needsValue || constant) { missing(K.ASSIGN, "expected initializer") }
        else if (!typed) { missing(K.ASSIGN, "expected type or initializer") }
    }

    private func functionName(): Unit {
        if (eat(K.LSQUARE)) { expect(K.RSQUARE) }
        else if (eat(K.LPAREN)) { expect(K.RPAREN) }
        else if (k == K.NOT || k == K.BITNOT || OperatorTable.precedence(k) > 0) { bump() }
        else { name() }
    }

    func signature(): Unit {
        if (k == K.LT) { typeArgs(true) }
        parameters(false)
        while (k == K.LPAREN && !nl) {
            error("unexpected additional parameter list")
            parameters(false)
        }
        if (eat(K.COLON)) { parseType() }
        constraints()
        if (k == K.LCURL) { block() }
    }

    private func nominal(m: Int64, op: K): Unit {
        retag(m, if (op == K.STRUCT) { S.StructDecl } else if (op == K.CLASS) { S.ClassDecl }
            else if (op == K.INTERFACE) { S.InterfaceDecl } else if (op == K.ENUM) { S.EnumDecl } else { S.ExtendDecl })
        bump()
        if (op != K.EXTEND) { name() }
        if (k == K.LT) { typeArgs(true) }
        if (op == K.EXTEND) { parseType() }
        if (k == K.UPPERBOUND) { bounds() }
        constraints()
        members(op)
    }
}
