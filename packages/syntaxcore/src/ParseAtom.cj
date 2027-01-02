package cjsyntax

internal func literalKind(k: K): Bool {
    (k.code >= K.INTEGER_LITERAL.code && k.code <= K.FLOAT_LITERAL.code) ||
        (k.code >= K.RUNE_LITERAL.code && k.code <= K.UNIT_LITERAL.code)
}

extend ParserCore {
    func literalExpr(): Unit {
        let i = cursor.index
        bump()
        if (input.holes.contains(i)) {
            for (part in input.holes[i]) {
                let nested = ParserCore(part, ParserOptions(localMode: options.localMode,
                    effects: options.effects, interop: options.interop, compileCommon: options.compileCommon,
                    compilePlatform: options.compilePlatform))
                nested.start(S.Interpolation)
                if (nested.k == K.END) { nested.error("empty interpolation") }
                nested.statements(false)
                if (nested.k != K.END) { nested.error("unexpected interpolation suffix") }
                nested.emitRows(nested.cursor.index)
                nested.finish()
                for (j in part.diagnostics.size..nested.errors.size) {
                    events.add(ParseEvent(EventKind.Error, S.Invalid, errors.size))
                    errors.add(nested.errors[j])
                }
                children.add(ParseResult(nested))
            }
        }
    }

    func atom(m: Int64): Unit {
        let op = k
        if (literalKind(op)) { retag(m, S.Literal); literalExpr() }
        else if (op == K.LPAREN) {
            retag(m, S.Paren)
            bump()
            if (k == K.RPAREN) { retag(m, S.Literal) }
            while (k != K.RPAREN && k != K.END) {
                if (isName(k) && peek(1) == K.COLON) { bump(); bump(); retag(m, S.Tuple) }
                expr(0)
                if (!eat(K.COMMA)) { break }
                retag(m, S.Tuple)
            }
            expect(K.RPAREN)
        } else if (op == K.LSQUARE) { retag(m, S.ArrayExpr); arguments(K.RSQUARE) }
        else if (op == K.LCURL || annotatedLambda()) { retag(m, S.Lambda); lambdaBody(false) }
        else if (op == K.QUOTE) { retag(m, S.Quote); quoteExpr() }
        else if (op == K.VARRAY) { varrayType() }
        else if (op == K.AT || op == K.AT_EXCL) {
            retag(m, S.MacroCall)
            let macroName = input.raw(peekIndex(1))
            if (!macroCall()) {
                if (k == K.FUNC || k == K.LET || k == K.VAR || k == K.CLASS || k == K.STRUCT || k == K.ENUM) {
                    declaration()
                } else if (k != K.LCURL && macroName != "sourceFile" && macroName != "sourceLine" &&
                    macroName != "sourcePackage") { error("expected macro input") }
            }
        }
        else if (op == K.IDENTIFIER && text() == "asm" && asmAhead()) { retag(m, S.InlineAsm); assembly() }
        else if (options.localMode && op == K.IDENTIFIER && text() == "exclave" && peek(1) == K.LCURL) {
            retag(m, S.Exclave); bump(); block()
        } else if (isName(op) || op == K.THIS || op == K.SUPER || op == K.WILDCARD || primitive(op)) {
            bump()
            probeTypeArgs()
        } else if (op == K.RANGEOP || op == K.CLOSEDRANGEOP) {
            retag(m, S.RangeExpr)
            bump()
            if (k != K.RSQUARE) { expr(OperatorTable.precedence(op) + 1) }
        } else { control(m) }
    }

    func lambda(tail: Bool): Unit {
        start(S.Lambda)
        lambdaBody(tail)
        finish()
    }

    private func lambdaBody(tail: Bool): Unit {
        if (k == K.AT) {
            let name = input.raw(peekIndex(1))
            if (name != "OverflowThrowing" && name != "OverflowWrapping" && name != "OverflowSaturating" &&
                name != "EnsurePreparedToMock") { error("annotation not allowed on lambda") }
            annotation()
        }
        expect(K.LCURL)
        let mark = Checkpoint(this)
        start(S.LambdaParameters)
        while (isName(k) || k == K.WILDCARD) {
            bump()
            if (eat(K.COLON)) { parseType() }
            if (!eat(K.COMMA)) { break }
        }
        finish()
        if (!eat(K.DOUBLE_ARROW)) {
            rollback(mark)
            if (!tail) { missing(K.DOUBLE_ARROW, "expected lambda arrow") }
        }
        statements(false)
        expect(K.RCURL)
    }
}
