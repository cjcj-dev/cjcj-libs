package cjsyntax

extend ParserCore {
    func file(): Unit {
        start(S.File)
        var headerAllowed = true
        while (k != K.END) {
            if (eat(K.SEMI)) { continue }
            let before = cursor.index
            let priorErrors = errors.size
            let op = declaration(scope: K.PACKAGE, headerAllowed: headerAllowed)
            headerAllowed = headerAllowed && op == K.FEATURES
            progress(before)
            if (errors.size == priorErrors) { separator(K.END) }
        }
        finish()
    }

    func separator(end: K): Unit {
        if (k != K.END && k != end && k != K.SEMI && !nl) {
            missing(K.SEMI, "expected newline or semicolon")
        }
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
