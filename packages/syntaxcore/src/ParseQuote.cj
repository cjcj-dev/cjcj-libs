package cjsyntax

extend ParserCore {
    // Quotes can intentionally contain unmatched braces or brackets.
    func quoteExpr(): Unit {
        bump()
        if (nl) { error("newline before quote body") }
        expect(K.LPAREN)
        var parens = 0
        while (k != K.END && (parens > 0 || k != K.RPAREN)) {
            if (k == K.DOLLAR || k == K.DOLLAR_IDENTIFIER) {
                start(S.Splice)
                if (eat(K.DOLLAR)) {
                    expect(K.LPAREN)
                    if (k == K.RETURN || k == K.WHILE || k == K.DO || k == K.TRY || k == K.FOR || k == K.THROW ||
                        k == K.BREAK || k == K.CONTINUE) { error("invalid quote interpolation") }
                    expr(0)
                    expect(K.RPAREN)
                } else { bump() }
                finish()
            } else if (k == K.ILLEGAL && text() == "\\") { bump(); bump() }
            else {
                if (k == K.LPAREN) { parens++ } else if (k == K.RPAREN) { parens-- }
                bump()
            }
        }
        expect(K.RPAREN)
    }
}
