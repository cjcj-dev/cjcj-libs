package cjsyntax

import std.collection.*

public struct ModifierRules {
    public static func modifier(k: TokenKind): Bool {
        (k.code >= K.STATIC.code && k.code <= K.OPERATOR.code) || k == K.COMMON || k == K.SPECIFIC ||
            k == K.EXCLAVE || k == K.DEMODE
    }
    public static func access(k: TokenKind): Bool { k.code >= K.PUBLIC.code && k.code <= K.PROTECTED.code }
    public static func allowed(m: TokenKind, decl: TokenKind, scope: TokenKind): Bool {
        if (scope == K.SENTINEL || scope == K.FOREIGN || decl == K.AT) { return true }
        if (m == K.EXCLAVE) { return decl == K.FUNC || decl == K.INIT }
        if (scope == K.FUNC) { return m == K.CONST || (m == K.UNSAFE && decl == K.FUNC) }
        let multi = m == K.COMMON || m == K.SPECIFIC
        if (scope == K.PACKAGE) {
            if (decl == K.PACKAGE) { return access(m) && m != K.PRIVATE }
            if (decl == K.MAIN) { return m == K.UNSAFE }
            if (decl == K.EXTEND) { return false }
            if (access(m)) { return true }
            if (decl == K.IMPORT || decl == K.TYPE || decl == K.MACRO) { return false }
            if (multi) { return true }
            if (decl == K.CLASS || decl == K.INTERFACE) {
                return m == K.OPEN || m == K.SEALED || m == K.FOREIGN || (decl == K.CLASS && m == K.ABSTRACT)
            }
            if (decl == K.ENUM) { return m == K.FOREIGN }
            if (decl == K.FUNC) { return m == K.CONST || m == K.FOREIGN || m == K.UNSAFE }
            return m == K.FOREIGN && (decl == K.VAR || decl == K.LET)
        }
        if (decl == K.BITNOT) { return false }
        if (access(m)) { return scope != K.INTERFACE || m == K.PUBLIC }
        if (isName(decl)) { return m == K.CONST }
        if (multi || m == K.STATIC) { return true }
        if (decl == K.INIT) { return m == K.CONST }
        if (decl == K.VAR || decl == K.LET || decl == K.CONST) { return m == K.DEMODE }
        if (decl == K.FUNC && (m == K.OPERATOR || m == K.UNSAFE || m == K.CONST)) { return true }
        if (m == K.MUT) { return scope != K.ENUM && (scope != K.CLASS || decl == K.PROP) }
        if (m == K.OVERRIDE || m == K.REDEF) { return scope != K.EXTEND }
        if (m == K.OPEN) { return scope == K.CLASS || scope == K.INTERFACE }
        return scope == K.CLASS && m == K.ABSTRACT
    }

    public static func conflict(a: TokenKind, b: TokenKind, decl: TokenKind): Bool {
        if (a == b || (access(a) && access(b))) { return true }
        if (a == K.STATIC || b == K.STATIC) {
            let other = if (a == K.STATIC) { b } else { a }
            return other == K.OVERRIDE || other == K.OPEN || other == K.OPERATOR || other == K.DEMODE ||
                (other == K.MUT && decl == K.FUNC) || (decl == K.INIT && access(other))
        }
        if (a == K.REDEF || b == K.REDEF) {
            let other = if (a == K.REDEF) { b } else { a }
            return other == K.OVERRIDE || other == K.OPEN || other == K.OPERATOR
        }
        if (a == K.SEALED || b == K.SEALED) {
            let other = if (a == K.SEALED) { b } else { a }
            return access(other) && other != K.PUBLIC
        }
        if (a == K.FOREIGN || b == K.FOREIGN) {
            let other = if (a == K.FOREIGN) { b } else { a }
            return other == K.UNSAFE || other == K.CONST || other == K.EXCLAVE || other == K.COMMON
        }
        return (a == K.COMMON && b == K.SPECIFIC) || (a == K.SPECIFIC && b == K.COMMON)
    }
}

extend ParserCore {
    func localModifier(): Bool {
        if (!options.localMode || k != K.IDENTIFIER || (text() != "demode" && text() != "exclave")) { return false }
        let next = peek(1)
        return next == K.VAR || next == K.LET || next == K.FUNC || next == K.INIT || next == K.CONST || ModifierRules.modifier(next)
    }

    func modifierAhead(): Bool {
        if (TokenSpec.contextual(k) && peek(1) == K.LPAREN) { return false }
        if (k == K.CONST) {
            let next = peek(1)
            return next == K.FUNC || next == K.INIT || (isName(next) && peek(2) == K.LPAREN) ||
                (ModifierRules.modifier(next) && peek(2) != K.ASSIGN && peek(2) != K.COLON)
        }
        if (k == K.FOREIGN && peek(1) == K.LCURL) { return false }
        if (k == K.IDENTIFIER && text() == "platform") {
            let next = peek(1)
            return next == K.FUNC || next == K.LET || next == K.VAR || next == K.CLASS || next == K.STRUCT ||
                next == K.INTERFACE || next == K.ENUM || next == K.PROP || next == K.INIT || ModifierRules.modifier(next)
        }
        return ModifierRules.modifier(k) || localModifier()
    }

    func modifiers(scope!: K = K.SENTINEL, seen!: HashMap<Int64, K> = HashMap<Int64, K>()): Unit {
        if (!modifierAhead()) { return }
        start(S.Modifiers)
        let startRow = cursor.index
        while (modifierAhead()) { bump() }
        for (i in startRow..cursor.index where !TokenSpec.trivia(input.kind(i))) {
            let mod = modifierKind(i)
            if (seen.contains(mod.code)) {
                errorAt(i, "duplicate modifier")
                continue
            }
            if ((mod == K.COMMON || mod == K.SPECIFIC) && !options.compileCommon && !options.compilePlatform) {
                errorAt(i, "multiplatform declarations are disabled")
            }
            if (!ModifierRules.allowed(mod, k, scope)) { errorAt(i, "modifier not allowed in this scope") }
            // Only distinct kinds enter this loop, bounded by the modifier vocabulary.
            for ((_, prior) in seen) {
                if (ModifierRules.conflict(mod, prior, k)) { errorAt(i, "conflicting modifiers"); break }
            }
            seen.add(mod.code, mod)
        }
        finish()
    }

    private func modifierKind(i: Int64): K {
        if (input.kind(i) != K.IDENTIFIER) { return input.kind(i) }
        if (input.raw(i) == "platform") { return K.SPECIFIC }
        return if (input.raw(i) == "demode") { K.DEMODE } else { K.EXCLAVE }
    }
}
