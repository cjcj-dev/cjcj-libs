package cjsyntax

extend ParserCore {
    func featureSet(): Unit {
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
    }
}
