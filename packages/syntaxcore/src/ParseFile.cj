package cjsyntax

extend ParserCore {
    func file(): Unit {
        start(S.File)
        while (k != K.END) {
            let before = cursor.index
            if (!eat(K.SEMI)) { declaration(scope: K.PACKAGE) }
            progress(before)
        }
        finish()
    }

    func packageHeader(): Unit {
        start(S.PackageHeader)
        eat(K.MACRO)
        expect(K.PACKAGE)
        do {
            if (!eat(K.PACKAGE_IDENTIFIER)) { name() }
        } while (eat(K.DOUBLE_COLON) || eat(K.DOT))
        finish()
    }
}
