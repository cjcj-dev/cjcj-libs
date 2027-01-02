package cjsyntax

extend ParserCore {
    func declarationAhead(): Bool {
        if (k == K.UNSAFE && peek(1) == K.LCURL) { return false }
        if (builtin()) { return !annotatedLambda() }
        if (k == K.AT) { return annotatedDecl() || modalAhead() }
        return k == K.CLASS || k == K.STRUCT || k == K.INTERFACE || k == K.ENUM || k == K.EXTEND ||
            k == K.TYPE || k == K.PROP || k == K.MACRO || k == K.MAIN || k == K.FUNC || k == K.INIT ||
            k == K.LET || k == K.VAR || k == K.CONST || k == K.FOREIGN || k == K.AT_EXCL ||
            (k == K.BITNOT && peek(1) == K.INIT) || modifierAhead()
    }

    func fragment(): Unit {
        while (eat(K.SEMI)) {}
        if (k == K.END) { error("expected fragment"); return }
        while (k != K.END) {
            let before = cursor.index
            match (options.fragmentKind) {
                case Declaration => declaration()
                case Type => parseType()
                case Pattern => pattern()
                case Expression => expr(0)
                case Auto => autoFragment()
            }
            if (cursor.index == before) { break }
            if (eat(K.COMMA)) { continue }
            if (eat(K.SEMI)) {
                while (eat(K.SEMI)) {}
            } else if (!nl || !fragmentStart()) { break }
        }
    }

    private func fragmentStart(): Bool {
        return declarationAhead() || isName(k) || literalKind(k) || primitive(k) || k == K.WILDCARD ||
            k == K.AT || k == K.LPAREN || k == K.LSQUARE || k == K.LCURL || k == K.THIS || k == K.SUPER ||
            k == K.VARRAY || k == K.THISTYPE || k == K.QUEST || k == K.IF || k == K.MATCH || k == K.TRY ||
            k == K.WHILE || k == K.FOR || k == K.DO || k == K.SPAWN || k == K.UNSAFE || k == K.QUOTE ||
            k == K.RETURN || k == K.THROW || k == K.BREAK || k == K.CONTINUE || k == K.SYNCHRONIZED ||
            k == K.SUB || k == K.BITNOT || k == K.NOT || k == K.PERFORM || k == K.RESUME
    }

    private func autoFragment(): Unit {
        if (declarationAhead()) { declaration(); return }
        if ((k == K.WILDCARD && peek(1) != K.ASSIGN) || (isName(k) && peek(1) == K.COLON)) { pattern(); return }
        if (k == K.QUEST || k == K.COALESCING || k == K.THISTYPE) { parseType(); return }
        // Prefer expressions on ambiguous names, calls and tuples. A type probe
        // must consume the entire item and leave no diagnostics behind.
        if (primitive(k) || k == K.VARRAY || k == K.LPAREN || (isName(k) && peek(1) == K.LT)) {
            let mark = Checkpoint(this)
            parseType()
            if (errors.size == mark.errorCount && (nl || k == K.END || k == K.SEMI || k == K.COMMA)) {
                if (let S.FunctionType <- events[mark.eventCount + 1].node) { return }
                if (input.kind(mark.cursor.index) != K.LPAREN) { return }
            }
            rollback(mark)
        }
        expr(0)
    }
}
