package cjsyntax

extend ParserCore {
    func macroCall(): Bool {
        start(S.MacroCall)
        bump()
        if (nl) { error("newline before macro name") }
        do { name() } while (eat(K.DOT) || eat(K.DOUBLE_COLON))
        if (k == K.LSQUARE) { tokenGroup() }
        let complete = k == K.LPAREN
        if (complete) { tokenGroup() }
        finish()
        return complete
    }

    func tokenGroup(): Unit {
        if (!enter()) { return }
        let end = if (k == K.LPAREN) { K.RPAREN } else if (k == K.LCURL) { K.RCURL } else { K.RSQUARE }
        bump()
        macroNodes(end)
        expect(end)
        depth--
    }

    func macroNodes(end: K): Unit {
        start(S.MacroNodes)
        while (k != end && k != K.END) {
            if (k == K.LPAREN || k == K.LCURL || k == K.LSQUARE) { tokenGroup() }
            else if (k == K.ILLEGAL && text() == "\\") { bump(); bump() }
            else {
                if (k == K.RPAREN || k == K.RCURL || k == K.RSQUARE) { error("unmatched macro delimiter") }
                bump()
            }
        }
        finish()
    }
}
