package cjsyntax

extend ParserCore {
    func pattern(): Bool {
        if (!enter()) { return false }
        let m = start(S.BindingPattern)
        if (literalKind(k) || k == K.SUB) {
            retag(m, S.ConstantPattern)
            eat(K.SUB)
            if (literalKind(k)) { literalExpr() } else { error("expected literal") }
        } else if (k == K.LPAREN) {
            retag(m, S.TuplePattern)
            patternList()
        } else if (!eat(K.WILDCARD)) {
            name()
            if (k == K.LT) { typeArgs(false) }
            while (eat(K.DOT)) { name() }
            if (k == K.LPAREN) {
                retag(m, S.ConstructorPattern)
                patternList()
            }
        }
        let typed = eat(K.COLON)
        if (typed) { retag(m, S.TypePattern); parseType() }
        finish()
        depth--
        return typed
    }

    private func patternList(): Unit {
        bump()
        while (k != K.RPAREN && k != K.END) {
            pattern()
            if (!eat(K.COMMA)) { break }
        }
        expect(K.RPAREN)
    }
}
