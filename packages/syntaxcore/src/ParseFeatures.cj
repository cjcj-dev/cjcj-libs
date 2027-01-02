package cjsyntax

extend ParserCore {
    func fileFeatures(): Unit {
        // Leading annotations belong to the first declaration if there is no directive.
        let mark = Checkpoint(this)
        start(S.Declaration)
        while (builtin()) {
            if (input.raw(peekIndex(1)) != "NonProduct") { error("unexpected annotation on features") }
            annotation()
        }
        if (k != K.FEATURES) { rollback(mark); return }
        start(S.Features)
        bump()
        expect(K.LCURL)
        while (k != K.END && k != K.RCURL) {
            start(S.Feature)
            do { name() } while (eat(K.DOT))
            finish()
            if (!eat(K.COMMA)) { break }
        }
        expect(K.RCURL)
        finish()
        finish()
    }
}
