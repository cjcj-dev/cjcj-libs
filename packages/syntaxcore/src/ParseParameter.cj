package cjsyntax

extend ParserCore {
    func parameters(accessor: Bool): Unit {
        start(S.Parameters)
        expect(K.LPAREN)
        var named = false
        while (k != K.END && k != K.RPAREN) {
            named = parameter(accessor, namedBefore: named)
            if (!eat(K.COMMA)) { break }
        }
        expect(K.RPAREN)
        finish()
    }

    func parameter(accessor: Bool, namedBefore!: Bool = false): Bool {
        let m = start(S.Parameter)
        var complete = false
        var named = false
        while (k == K.AT || k == K.AT_EXCL) {
            if (builtin()) { annotation() } else {
                retag(m, S.MacroExpandParam)
                complete = macroCall()
                if (complete) { break }
            }
        }
        if (!complete && !eat(K.ELLIPSIS)) {
            while ((ModifierRules.access(k) && peek(1) != K.COLON && peek(1) != K.NOT) || k == K.LET ||
                k == K.VAR || k == K.INOUT || k == K.MUT) { bump() }
            if (eat(K.THIS)) { localMode() }
            else {
                if (!eat(K.WILDCARD)) { name() }
                named = eat(K.NOT)
                if (namedBefore && !named) { error("unnamed parameter after named parameter") }
                if (!accessor || k == K.COLON) { expect(K.COLON); parseType() }
                if (k == K.ASSIGN && !named) { error("only named parameters can have defaults") }
                if (eat(K.ASSIGN)) { expr(0) }
                eat(K.ELLIPSIS)
            }
        }
        finish()
        return namedBefore || named
    }
}
