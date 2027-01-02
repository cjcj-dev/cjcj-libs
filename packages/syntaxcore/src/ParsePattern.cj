package cjsyntax

extend ParserCore {
    func pattern(inDecl!: Bool = false, binding!: Bool = false): Unit {
        if (!enter()) { return }
        let m = start(S.Invalid)
        if (literalKind(k) || k == K.SUB || (k == K.LPAREN && peek(1) == K.RPAREN)) {
            if (binding) { error("expected binding pattern") }
            retag(m, S.ConstPattern)
            start(S.Literal)
            if (eat(K.LPAREN)) { expect(K.RPAREN) }
            else if (eat(K.SUB)) {
                if (k == K.INTEGER_LITERAL || k == K.FLOAT_LITERAL) { literalExpr() }
                else { error("expected numeric literal") }
            } else { literalExpr() }
            finish()
        } else if (k == K.LPAREN) {
            retag(m, S.TuplePattern)
            patternList(inDecl, false)
        } else if (isName(k) && (peek(1) == K.DOT || peek(1) == K.LT || peek(1) == K.LPAREN)) {
            retag(m, S.EnumPattern)
            enumPath()
            if (k == K.LPAREN) { patternList(inDecl, true) }
        } else if (k == K.WILDCARD || isName(k)) {
            let typed = !binding && peek(1) == K.COLON
            let base = if (k == K.WILDCARD) { S.WildcardPattern }
                else if (typed || inDecl) { S.VarPattern } else { S.VarOrEnumPattern }
            if (typed) {
                retag(m, S.TypePattern)
                start(base); bump(); finish()
                bump(); parseType()
            } else { retag(m, base); bump() }
        } else { missing(K.IDENTIFIER, "expected pattern") }
        finish()
        depth--
    }

    private func enumPath(): Unit {
        var part = start(S.Reference)
        var previousGeneric = false
        while (true) {
            name()
            let generic = k == K.LT
            if (generic) { typeArgs(false) }
            finish()
            if (k != K.DOT) {
                if (generic) { error("type arguments on enum case") }
                break
            }
            if (previousGeneric) { error("type arguments before enum qualifier") }
            previousGeneric = generic
            part = precede(part, S.Member)
            bump()
        }
    }

    private func patternList(inDecl: Bool, payload: Bool): Unit {
        bump()
        pattern(inDecl: inDecl)
        if (!payload && k != K.COMMA) { error("expected more than one tuple field") }
        while (eat(K.COMMA)) { pattern(inDecl: inDecl) }
        expect(K.RPAREN)
    }

    func handlerPattern(command: Bool): Unit {
        if (!command && k == K.WILDCARD && peek(1) != K.COLON) {
            start(S.WildcardPattern); bump(); finish()
            return
        }
        start(if (command) { S.CommandTypePattern } else { S.ExceptTypePattern })
        start(if (k == K.WILDCARD) { S.WildcardPattern } else { S.VarPattern })
        if (!eat(K.WILDCARD)) { name() }
        finish()
        expect(K.COLON)
        do {
            if (parseType() && !command) { error("modal exception type") }
        } while (eat(K.BITOR))
        finish()
    }
}
