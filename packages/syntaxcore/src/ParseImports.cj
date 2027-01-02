package cjsyntax

extend ParserCore {
    func importSpec(): Unit {
        start(S.Import)
        bump()
        importPath(true)
        finish()
    }

    private func importPath(group: Bool): Unit {
        do {
            if (group && k == K.LCURL) {
                start(S.ImportGroup)
                bump()
                do { importPath(false) } while (eat(K.COMMA) && k != K.RCURL)
                expect(K.RCURL)
                finish()
                return
            }
            if (eat(K.MUL)) { return }
            if (!eat(K.PACKAGE_IDENTIFIER)) { name() }
        } while (eat(K.DOUBLE_COLON) || eat(K.DOT))
        if (k == K.AS) { start(S.Alias); bump(); name(); finish() }
    }
}
