package cjsyntax

extend ParserCore {
    func members(owner: K): Unit {
        start(S.MemberList)
        expect(K.LCURL)
        if (owner == K.ENUM) { enumCases() }
        while (k != K.END && k != K.RCURL) {
            let before = cursor.index
            if (eat(K.SEMI)) { continue }
            let priorErrors = errors.size
            declaration(scope: owner)
            progress(before)
            if (errors.size == priorErrors) { separator(K.RCURL) }
        }
        expect(K.RCURL)
        finish()
    }

    func enumCases(): Unit {
        eat(K.BITOR)
        do {
            start(S.EnumCase)
            if (!annotations() && !eat(K.ELLIPSIS)) {
                name()
                if (eat(K.LPAREN)) {
                    if (k == K.RPAREN) { missing(K.IDENTIFIER, "expected enum payload type") }
                    while (k != K.RPAREN && k != K.END) {
                        parseType()
                        if (!eat(K.COMMA)) { break }
                    }
                    expect(K.RPAREN)
                }
            }
            finish()
        } while (eat(K.BITOR))
    }

    func propertyDecl(): Unit {
        bump()
        name()
        expect(K.COLON)
        parseType()
        if (eat(K.LCURL)) {
            while (k != K.END && k != K.RCURL) {
                let before = cursor.index
                specialMember(true)
                eat(K.SEMI)
                progress(before)
            }
            expect(K.RCURL)
        }
    }

    func specialMember(accessor: Bool): Unit {
        start(if (accessor) { S.PropertyMember } else { S.PrimaryConstructor })
        if (!annotations()) {
            modifiers()
            if (accessor && text() != "get" && text() != "set") { error("expected get or set") }
            name()
            if (accessor) { parameters(true); block() } else { signature(kind: K.IDENTIFIER) }
        }
        finish()
    }
}
