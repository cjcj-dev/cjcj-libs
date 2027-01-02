package cjsyntax

extend ParserCore {
    func macroCall(): Bool {
        start(S.MacroCall)
        bump()
        if (nl) { error("newline before macro name") }
        do { name() } while (eat(K.DOT) || eat(K.DOUBLE_COLON))
        if (k == K.LSQUARE) { tokenGroup() }
        let complete = k == K.LPAREN
        if (complete) { tokenGroup() }
        finish()
        return complete
    }

    func tokenGroup(): Unit {
        if (!enter()) { return }
        let end = if (k == K.LPAREN) { K.RPAREN } else if (k == K.LCURL) { K.RCURL } else { K.RSQUARE }
        bump()
        rawMacroInput(end)
        expect(end)
        depth--
    }

    private func rawMacroInput(end: K): Unit {
        start(S.TokenGroup)
        while (k != end && k != K.END) {
            if (k == K.LPAREN || k == K.LCURL || k == K.LSQUARE) { tokenGroup() }
            else if (k == K.ILLEGAL && text() == "\\") { bump(); bump() }
            else {
                if (k == K.RPAREN || k == K.RCURL || k == K.RSQUARE) { error("unmatched macro delimiter") }
                bump()
            }
        }
        finish()
    }

    func macroNodes(): Unit {
        start(S.MacroNodes)
        match (options.macroScope) {
            case TopLevel => expandedItems(K.PACKAGE)
            case ClassBody => expandedItems(K.CLASS)
            case StructBody => expandedItems(K.STRUCT)
            case InterfaceBody => expandedItems(K.INTERFACE)
            case EnumBody => expandedItems(K.ENUM)
            case ExtendBody => expandedItems(K.EXTEND)
            case ForeignBody => expandedItems(K.FOREIGN)
            case Block => expandedItems(K.FUNC)
            case Expression => expandedItems(K.SENTINEL)
            case Parameters => expandedParameters(false)
            case PrimaryParameters => expandedParameters(true)
            case Arguments =>
                while (k != K.END) {
                    let before = cursor.index
                    expr(0)
                    progress(before)
                    if (k != K.END) { expect(K.COMMA) }
                }
        }
        finish()
    }

    private func expandedItems(scope: K): Unit {
        while (k != K.END) {
            if (eat(K.SEMI)) { continue }
            let before = cursor.index
            if (scope == K.SENTINEL) { expr(0) }
            else if (scope == K.ENUM && (k == K.BITOR || (isName(k) && !modifierAhead()))) { enumCases() }
            else if (scope == K.FOREIGN || (k == K.AT && !builtin()) || declarationAhead() ||
                ((scope == K.CLASS || scope == K.STRUCT) && isName(k) && peek(1) == K.LPAREN) ||
                (scope == K.PACKAGE && k == K.IDENTIFIER && text() == "globalAsm" && peek(1) == K.LPAREN)) {
                let op = declaration(scope: scope)
                if (op == K.FEATURES) { error("unexpected file directive in macro expansion") }
            } else { expr(0) }
            progress(before)
            separator(K.END)
        }
    }

    private func expandedParameters(primary: Bool): Unit {
        let state = ParameterState()
        // The first comma switches the rest of the expansion to list syntax.
        var commaList = eat(K.COMMA)
        while (k != K.END) {
            while (eat(K.SEMI)) {}
            if (k == K.END) { break }
            let before = cursor.index
            parameter(false, state: state, primary: primary)
            progress(before)
            if (k == K.END) { break }
            if (eat(K.COMMA)) { commaList = true; continue }
            if (!commaList && (k == K.SEMI || nl)) { continue }
            if (commaList) { missing(K.COMMA, "expected ','") } else { separator(K.END) }
            // Keep the unparsed suffix lossless without inventing extra parameters.
            while (k != K.END) { bump() }
        }
    }
}
