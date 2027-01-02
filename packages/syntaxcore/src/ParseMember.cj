package cjsyntax

extend ParserCore {
    func members(owner: K, mods: DeclModifiers): Unit {
        if (owner == K.CLASS && k != K.LCURL) {
            error("expected '{'")
            // A malformed inheritance list can still have a body. Never use
            // the following declaration's opening brace as the class body.
            while (k != K.LCURL && k != K.RCURL && k != K.END && k != K.SEMI &&
                k != K.AT && k != K.IMPORT && k != K.PACKAGE && !declarationAhead()) {
                if (k == K.IDENTIFIER && text() == "globalAsm" && peek(1) == K.LPAREN) { break }
                bump()
            }
            if (k != K.LCURL) {
                start(S.MemberList)
                missingToken(K.LCURL)
                finish()
                return
            }
        }
        start(S.MemberList)
        expect(K.LCURL)
        if (owner == K.ENUM) { enumCases() }
        while (k != K.END && k != K.RCURL) {
            let before = cursor.index
            if (eat(K.SEMI)) { continue }
            let priorErrors = errors.size
            declaration(scope: owner, parent: mods)
            progress(before)
            if (owner != K.FOREIGN && errors.size == priorErrors) { separator(K.RCURL) }
        }
        expect(K.RCURL)
        finish()
    }

    func checkMemberModifiers(marker: Int64, member: DeclModifiers, outer: DeclModifiers): Unit {
        if (!options.compileCommon && !options.compilePlatform) { return }
        if (!outer.has(K.SPECIFIC) && (member.has(K.SPECIFIC) || (member.has(K.COMMON) && !outer.has(K.COMMON)))) {
            errorAt(events[marker].index, "multiplatform member does not match enclosing declaration")
            outer.mismatched = true
        }
    }

    // A macro may replace its input, so an expanded member does not count as a constructor.
    func constructorDeclared(marker: Int64, owner: Option<DeclModifiers>): Unit {
        for (i in marker + 1..events.size) {
            if (let S.MacroCall <- events[i].node) { return }
        }
        if (let Some(outer) <- owner) { outer.constructed = true }
    }

    // A mismatched member already invalidates the declaration in the compiler.
    func checkConstructor(mods: DeclModifiers): Unit {
        if (!options.compileCommon && !options.compilePlatform) { return }
        if (mods.has(K.COMMON) && !mods.constructed && !mods.mismatched) {
            errorAt(mods.name, "common type requires a constructor")
        }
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
        let m = start(if (accessor) { S.PropertyMember } else { S.PrimaryConstructor })
        if (!annotations()) {
            let mods = DeclModifiers()
            modifiers(mods)
            checkModifiers(mods, K.SENTINEL, m)
            if (accessor && text() != "get" && text() != "set") { error("expected get or set") }
            name()
            if (accessor) { parameters(true); block() } else { signature(kind: K.IDENTIFIER) }
        }
        finish()
    }
}
