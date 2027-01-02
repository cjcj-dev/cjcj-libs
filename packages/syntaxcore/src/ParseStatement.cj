package cjsyntax

extend ParserCore {
    func statements(inCase: Bool): Unit {
        while (k != K.RCURL && k != K.END && (!inCase || k != K.CASE)) {
            let before = cursor.index
            statement()
            if (cursor.index > before && !nl && k != K.RCURL && k != K.END && (!inCase || k != K.CASE) &&
                input.kind(emitted - 1) != K.SEMI) { missing(K.SEMI, "expected newline or semicolon") }
            progress(before)
        }
    }

    func statement(): Unit {
        start(S.Statement)
        if (!eat(K.SEMI)) {
            let before = cursor.index
            while (builtin() && !annotatedLambda()) { annotation() }
            if (k == K.LET || k == K.VAR || k == K.CONST || k == K.FUNC || k == K.ENUM ||
                modalAhead() || statementModifier() ||
                (k == K.AT && !builtin() && annotatedDecl())) {
                declaration(scope: K.FUNC, annotated: cursor.index > before)
            } else { expr(0) }
            eat(K.SEMI)
        }
        finish()
    }

    private func statementModifier(): Bool {
        if (!ModifierRules.modifier(k)) { return localModifier() }
        if (k == K.UNSAFE) { return peek(1) != K.LCURL }
        if (!TokenSpec.contextual(k)) { return true }
        let next = peek(1)
        // Interpolation streams end just before their closing brace.
        if (next == K.END) { return false }
        // Operators and delimiters precede WILDCARD in compiler token order.
        // Only '@' and '~' can continue a declaration prefix in that range.
        return next.code >= K.WILDCARD.code || next == K.AT || next == K.BITNOT
    }

    func block(): Unit {
        start(S.Block)
        if (eat(K.LCURL)) {
            statements(false)
            expect(K.RCURL)
        } else { missing(K.LCURL, "expected block") }
        finish()
    }

    private func guardExpr(): Unit {
        if (k == K.WHERE) {
            start(S.Guard)
            bump()
            expr(0)
            finish()
        }
    }

    private func condition(loop: Bool): Unit {
        expect(K.LPAREN)
        if (loop) { pattern(inDecl: true); expect(K.IN) }
        expr(0)
        guardExpr()
        expect(K.RPAREN)
    }

    func control(m: Int64): Unit {
        let op = k
        if (op == K.IF || op == K.WHILE || op == K.FOR || op == K.SYNCHRONIZED) {
            retag(m, if (op == K.IF) { S.IfExpr } else if (op == K.WHILE) { S.WhileExpr }
                else if (op == K.FOR) { S.ForExpr } else { S.Synchronized })
            bump()
            condition(op == K.FOR)
            block()
            if (op == K.IF && eat(K.ELSE)) {
                if (k == K.IF) { expr(0) } else { block() }
            }
        } else if (op == K.DO) {
            retag(m, S.DoWhile); bump(); block(); expect(K.WHILE); condition(false)
        } else if (op == K.LET) {
            retag(m, S.LetCondition)
            bump()
            do { pattern() } while (eat(K.BITOR))
            expect(K.BACKARROW)
            expr(OperatorTable.precedence(K.RANGEOP))
        } else if (op == K.MATCH) { retag(m, S.MatchExpr); matchExpr() }
        else if (op == K.TRY) { retag(m, S.TryExpr); tryExpr() }
        else if (op == K.SPAWN || op == K.UNSAFE) {
            retag(m, if (op == K.SPAWN) { S.Spawn } else { S.UnsafeBlock })
            bump()
            if (op == K.SPAWN && k == K.LPAREN) { arguments(K.RPAREN) }
            if (op == K.SPAWN && (k == K.LCURL || annotatedLambda())) { lambda(true) } else { block() }
        } else if (op == K.RETURN || op == K.THROW || op == K.CONTINUE || op == K.BREAK) {
            retag(m, S.Jump)
            bump()
            if (op == K.THROW || (op == K.RETURN && !nl && k != K.RCURL && k != K.SEMI && k != K.CASE &&
                k != K.END && k != K.COMMA && k != K.RPAREN)) { expr(0) }
        } else if (op == K.PERFORM || op == K.RESUME) {
            retag(m, S.Effect)
            bump()
            if (op == K.PERFORM || eat(K.WITH) || eat(K.THROWING)) { expr(0) }
        } else { retag(m, S.Invalid); missing(K.IDENTIFIER, "expected expression") }
    }

    private func matchExpr(): Unit {
        bump()
        let selector = k == K.LPAREN
        if (selector) { condition(false) }
        expect(K.LCURL)
        while (k == K.CASE) {
            start(S.MatchCase)
            bump()
            if (selector) {
                do { pattern() } while (eat(K.BITOR))
                guardExpr()
            } else { expr(0) }
            expect(K.DOUBLE_ARROW)
            if (k == K.CASE || k == K.RCURL) { error("empty match case") }
            statements(true)
            finish()
        }
        expect(K.RCURL)
    }

    private func tryExpr(): Unit {
        bump()
        let resource = eat(K.LPAREN)
        if (resource) {
            do { pattern(inDecl: true); expect(K.ASSIGN); expr(0) } while (eat(K.COMMA))
            expect(K.RPAREN)
        }
        block()
        if (!resource && k != K.CATCH && k != K.HANDLE && k != K.FINALLY) { error("expected catch or finally") }
        while (k == K.CATCH || k == K.HANDLE) {
            let command = k == K.HANDLE
            start(if (command) { S.HandleClause } else { S.CatchClause })
            bump()
            expect(K.LPAREN)
            handlerPattern(command)
            expect(K.RPAREN)
            block()
            finish()
        }
        if (k == K.FINALLY) { start(S.FinallyClause); bump(); block(); finish() }
    }
}
