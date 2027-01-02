package cjsyntax

internal class ParameterState {
    var named = false
    var member = false
}

extend ParserCore {
    func parameters(accessor: Bool, primary!: Bool = false): Unit {
        start(S.Parameters)
        expect(K.LPAREN)
        let state = ParameterState()
        while (k != K.END && k != K.RPAREN) {
            parameter(accessor, state: state, primary: primary)
            if (!eat(K.COMMA)) { break }
        }
        expect(K.RPAREN)
        finish()
    }

    func parameter(accessor: Bool, state!: ParameterState = ParameterState(), primary!: Bool = false): Unit {
        let m = start(S.Parameter)
        var complete = false
        while (k == K.AT || k == K.AT_EXCL) {
            if (builtin()) { annotation() } else {
                retag(m, S.MacroExpandParam)
                complete = macroCall()
                if (complete) { break }
            }
        }
        if (!complete && eat(K.ELLIPSIS)) {
            // Keep the stray name and its type in this parameter so the
            // closing parenthesis and return type stay with the signature.
            if (ellipsisNameAhead()) {
                error("expected ')'")
                bump()
                if (eat(K.COLON)) { parseType() }
            }
        } else if (!complete) {
            parameterModifiers(primary)
            let member = k == K.LET || k == K.VAR
            if (member) {
                if (!primary) { error("member parameter requires a primary constructor") }
                state.member = true
                bump()
            } else if (state.member) { error("ordinary parameter after member parameter") }
            if (eat(K.THIS)) { localMode() }
            else {
                let wildcard = eat(K.WILDCARD)
                if (!wildcard) { name() }
                let named = eat(K.NOT)
                if (wildcard && (member || named)) { error("expected parameter name") }
                if (state.named && !named) { error("unnamed parameter after named parameter") }
                state.named = state.named || named
                if (!accessor || k == K.COLON) { expect(K.COLON); parseType() }
                if (k == K.ASSIGN && !named) { error("only named parameters can have defaults") }
                if (eat(K.ASSIGN)) { expr(0) }
                eat(K.ELLIPSIS)
            }
        }
        finish()
    }

    private func ellipsisNameAhead(): Bool {
        // A newline can separate macro parameters or start the next declaration.
        if (nl || !isName(k)) { return false }
        let next = peek(1)
        if (TokenSpec.contextual(k)) { return next == K.COLON || next == K.RPAREN || next == K.COMMA }
        return next != K.LPAREN && !modifierAhead()
    }

    private func parameterModifiers(primary: Bool): Unit {
        let first = cursor.index
        let mods = DeclModifiers()
        while (modifierAhead() || k == K.CONST) {
            if (TokenSpec.contextual(k) && (peek(1) == K.COLON || peek(1) == K.NOT)) { break }
            readModifier(mods)
            bump()
        }
        if (mods.rows.isEmpty()) { return }
        if (!primary || (k != K.LET && k != K.VAR)) {
            errorAt(first, "only member parameters may have modifiers")
            return
        }
        for (i in mods.rows) {
            let access = input.kind(i)
            if (!ModifierRules.access(access)) {
                errorAt(i, "expected access modifier")
                continue
            }
            mods.kinds.add(access.code, access)
            if (mods.kinds.size > 1) { errorAt(i, "conflicting modifiers") }
        }
    }
}
