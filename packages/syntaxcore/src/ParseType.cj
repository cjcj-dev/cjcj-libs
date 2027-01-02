package cjsyntax

internal func isName(k: K): Bool { k == K.IDENTIFIER || TokenSpec.contextual(k) }
internal func primitive(k: K): Bool { k.code >= K.INT8.code && k.code <= K.UNIT.code }

extend ParserCore {
    func name(): Unit {
        if (isName(k)) { bump() } else { missing(K.IDENTIFIER, "expected identifier") }
    }

    func parseType(): Bool {
        if (!enter()) { return false }
        let m = start(S.Type)
        while (eat(K.QUEST)) {
            retag(m, S.OptionalType)
            if (nl) { error("newline after optional prefix") }
        }
        if (primitive(k) || k == K.THISTYPE) {
            start(S.PrimitiveType)
            bump()
            finish()
        } else if (k == K.VARRAY) { varrayType() }
        else if (k == K.LPAREN) { parenType() }
        else if (isName(k)) {
            start(S.RefType)
            do {
                name()
                if (k == K.LT) { typeArgs(false) }
            } while (eat(K.DOT))
            finish()
        } else { missing(K.IDENTIFIER, "expected type") }
        let modal = localMode()
        finish()
        depth--
        return modal
    }

    func varrayType(): Unit {
        start(S.VArrayType)
        bump()
        expect(K.LT)
        if (parseType()) { error("modal VArray component") }
        expect(K.COMMA)
        expect(K.DOLLAR)
        if (nl) { error("newline before VArray size") }
        if (!eat(K.INTEGER_LITERAL)) { missing(K.INTEGER_LITERAL, "expected VArray size") }
        expect(K.GT)
        finish()
    }

    private func parenType(): Unit {
        let m = start(S.TupleType)
        bump()
        var count = 0
        var named = 0
        var modal = false
        while (k != K.RPAREN && k != K.END) {
            if (isName(k) && peek(1) == K.COLON) { name(); bump(); named++ }
            modal = parseType() || modal
            count++
            if (!eat(K.COMMA)) { break }
        }
        if (named != 0 && named != count) { error("mixed named and unnamed types") }
        expect(K.RPAREN)
        if (eat(K.ARROW)) {
            retag(m, S.FunctionType)
            parseType()
        } else {
            if (modal) { error("modal type requires function parameter list") }
            if (count == 0) { missing(K.ARROW, "expected function type arrow") }
            if (count == 1) {
                retag(m, S.Paren)
                if (named > 0) { error("single named tuple element") }
            }
        }
        finish()
    }

    func typeArgs(parameters: Bool): Unit {
        start(if (parameters) { S.TypeParameters } else { S.TypeArguments })
        expect(K.LT)
        do {
            if (parameters) { name() }
            else if (parseType()) { error("modal type argument") }
            if (!eat(K.COMMA)) { break }
        } while (k != K.GT && k != K.RSHIFT && k != K.END)
        expect(K.GT)
        finish()
    }

    func probeTypeArgs(): Unit {
        if (k != K.LT) { return }
        let mark = Checkpoint(this)
        typeArgs(false)
        if (errors.size != mark.errorCount || (!nl && (isName(k) || literalKind(k)))) { rollback(mark) }
    }

    func bounds(): Unit {
        start(S.Bounds)
        expect(K.UPPERBOUND)
        do { parseType() } while (eat(K.BITAND))
        finish()
    }

    func constraints(): Unit {
        if (k != K.WHERE) { return }
        start(S.Constraints)
        bump()
        do {
            // A reserved type name before '<:' occupies the name slot, not
            // the first bound. Preserve the missing identifier for consumers.
            let invalidName = (primitive(k) || k == K.THISTYPE) && peek(1) == K.UPPERBOUND
            name()
            if (invalidName) { bump() }
            bounds()
        } while (eat(K.COMMA) && k != K.LCURL)
        finish()
    }
}
