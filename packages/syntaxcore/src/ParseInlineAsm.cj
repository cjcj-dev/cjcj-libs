package cjsyntax

internal func asmString(k: K): Bool { k.code >= K.STRING_LITERAL.code && k.code <= K.MULTILINE_RAW_STRING.code }

extend ParserCore {
    func asmAhead(): Bool {
        if (peek(1) != K.LPAREN || !asmString(peek(2))) { return false }
        var n = 2
        while (asmString(peek(n))) {
            if (peek(n + 1) != K.COMMA) { return false }
            n += 2
        }
        if (isName(peek(n)) && peek(n + 1) == K.ASSIGN) { n += 2 }
        let after = peek(n + 1)
        if (peek(n) == K.IN || peek(n) == K.CONST) { return true }
        if (peek(n) == K.INOUT) { return after == K.LPAREN }
        // Contextual clause names alone are also valid ordinary arguments.
        if (peek(n) != K.IDENTIFIER) { return false }
        return match (input.raw(peekIndex(n))) {
            case "sym" => isName(after) || primitive(after) || after == K.THIS || after == K.SUPER ||
                after == K.LPAREN || after == K.AT
            case "out" | "lateout" | "inlateout" | "options" | "clobber" | "clobber_abi" => after == K.LPAREN
            case _ => false
        }
    }

    func assembly(): Unit {
        bump()
        expect(K.LPAREN)
        if (!asmString(k)) { error("expected assembly template") }
        while (k != K.END && k != K.RPAREN) {
            if (asmString(k)) { bump() }
            else if (text() == "options" || text() == "clobber" || text() == "clobber_abi") {
                start(S.AsmOptions); bump()
                if (k == K.LPAREN) { tokenGroup() } else { error("expected assembly option list") }
                finish()
            } else {
                start(S.AsmOperand)
                if (isName(k) && peek(1) == K.ASSIGN) { bump(); bump() }
                let register = k != K.CONST && text() != "sym"
                bump()
                if (register) { expect(K.LPAREN); nameOrString(); expect(K.RPAREN) }
                expr(0)
                if (eat(K.DOUBLE_ARROW)) { expr(0) }
                finish()
            }
            if (!eat(K.COMMA)) { break }
        }
        expect(K.RPAREN)
    }

    private func nameOrString(): Unit { if (asmString(k)) { bump() } else { name() } }
}
