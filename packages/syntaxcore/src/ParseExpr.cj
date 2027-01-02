package cjsyntax

extend ParserCore {
    func expr(minimum: Int64): Unit {
        if (!enter()) { return }
        var left = operand()
        var previous = -1
        while (true) {
            let op = cursor.combinedKind()
            if (nl && (op == K.SUB || op == K.QUEST || op == K.COALESCING)) { break }
            let p = OperatorTable.precedence(op)
            let assign = OperatorTable.assignment(op)
            if (p < minimum || (p == 0 && !assign) || op == K.QUEST) { break }
            if (assign && !assignable(events[left].node)) { error("invalid assignment target") }
            if (previous == p && OperatorTable.nonAssociative(op)) { error("non-associative operators require parentheses") }
            previous = p
            let cast = op == K.AS || op == K.IS
            let range = op == K.RANGEOP || op == K.CLOSEDRANGEOP
            let node = if (assign) { S.Assignment } else if (cast) { S.Cast }
                else if (range) { S.RangeExpr } else { S.Binary }
            left = precede(left, node)
            expect(op)
            if (cast) {
                if (parseType()) { error("modal type in cast") }
            } else if (!range || k != K.RSQUARE) {
                expr(if (OperatorTable.rightAssociative(op)) { p } else { p + 1 })
                if (range && eat(K.COLON)) { expr(p + 1) }
            }
            finish()
        }
        depth--
    }

    private func assignable(node: S): Bool {
        match (node) {
            case Reference | Member | Subscript | Tuple | Paren | MacroCall => true
            case _ => false
        }
    }

    private func operand(): Int64 {
        var m = start(S.Reference)
        if (k == K.NOT || k == K.SUB || k == K.BITNOT || k == K.INOUT) {
            retag(m, S.Prefix)
            bump()
            if (nl) { error("newline after prefix operator") }
            expr(17)
        } else { atom(m) }
        finish()
        while (!nl || k == K.DOT) {
            if (k == K.LPAREN || k == K.LSQUARE) {
                let call = k == K.LPAREN
                m = precede(m, if (call) { S.Call } else { S.Subscript })
                arguments(if (call) { K.RPAREN } else { K.RSQUARE })
            } else if (k == K.DOT) {
                m = precede(m, S.Member)
                bump()
                name()
                probeTypeArgs()
            } else if ((k == K.QUEST && cursor.combinedKind() != K.COALESCING) || k == K.INCR || k == K.DECR) {
                if (k != K.QUEST && !assignable(events[m].node)) { error("invalid increment target") }
                m = precede(m, if (k == K.QUEST) { S.OptionalChain } else { S.Postfix })
                if (k == K.QUEST && peek(1) != K.DOT && peek(1) != K.LPAREN && peek(1) != K.LSQUARE && peek(1) != K.LCURL) {
                    error("expected optional chain suffix")
                }
                bump()
            } else if (trailing && (k == K.LCURL || annotatedLambda())) {
                m = precede(m, S.Call)
                lambda(true)
            } else if (modalAhead()) {
                m = precede(m, S.Call)
                localMode()
            } else { break }
            finish()
        }
        return m
    }

    func arguments(end: K): Unit {
        start(S.Arguments)
        bump()
        while (k != end && k != K.END) {
            argument()
            if (!eat(K.COMMA)) { break }
        }
        expect(end)
        finish()
    }

    func argument(): Unit {
        start(S.Argument)
        if (isName(k) && peek(1) == K.COLON) {
            bump(); bump()
            if (k == K.INOUT) { error("named argument cannot be inout") }
        }
        expr(0)
        finish()
    }
}
