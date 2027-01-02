package cjsyntax

import std.collection.*

public struct ModifierRules {
    public static func modifier(k: TokenKind): Bool {
        (k.code >= K.STATIC.code && k.code <= K.OPERATOR.code) || k == K.COMMON || k == K.SPECIFIC ||
            k == K.EXCLAVE || k == K.DEMODE
    }
    public static func access(k: TokenKind): Bool { k.code >= K.PUBLIC.code && k.code <= K.PROTECTED.code }
    private static func multiplatform(k: K): Bool { k == K.COMMON || k == K.SPECIFIC }

    public static func allowed(m: TokenKind, decl: TokenKind, scope: TokenKind): Bool {
        if (scope == K.FOREIGN) { return allowed(m, decl, K.PACKAGE) }
        if (decl == K.FOREIGN) { return scope == K.PACKAGE || scope == K.SENTINEL }
        if (multiplatform(m) && decl != K.AT) {
            if (scope == K.FUNC) { return false }
            if (decl == K.FUNC || decl == K.LET || decl == K.VAR || decl == K.CONST) { return true }
            if (decl == K.PROP || decl == K.INIT) { return scope != K.PACKAGE }
            return (scope == K.PACKAGE || scope == K.SENTINEL) &&
                (decl == K.CLASS || decl == K.STRUCT || decl == K.INTERFACE || decl == K.ENUM)
        }
        if (scope == K.SENTINEL || decl == K.AT) { return true }
        if (m == K.EXCLAVE) { return decl == K.FUNC || decl == K.INIT }
        if (scope == K.FUNC) { return m == K.CONST || (m == K.UNSAFE && decl == K.FUNC) }
        if (scope == K.PACKAGE) {
            if (decl == K.PACKAGE) { return access(m) && m != K.PRIVATE }
            if (decl == K.MAIN) { return m == K.UNSAFE }
            if (decl == K.EXTEND) { return false }
            if (access(m)) { return true }
            if (decl == K.IMPORT || decl == K.TYPE || decl == K.MACRO) { return false }
            if (decl == K.CLASS || decl == K.INTERFACE) {
                return m == K.OPEN || m == K.SEALED || m == K.FOREIGN || (decl == K.CLASS && m == K.ABSTRACT)
            }
            if (decl == K.ENUM) { return m == K.FOREIGN }
            if (decl == K.FUNC) { return m == K.CONST || m == K.FOREIGN || m == K.UNSAFE }
            return (m == K.FOREIGN || m == K.CONST) && (decl == K.VAR || decl == K.LET || decl == K.CONST)
        }
        if (decl == K.BITNOT) { return false }
        if (access(m)) { return scope != K.INTERFACE || m == K.PUBLIC }
        if (isName(decl)) { return m == K.CONST }
        if (m == K.STATIC) { return true }
        if (decl == K.INIT) { return m == K.CONST }
        if (decl == K.VAR || decl == K.LET || decl == K.CONST) { return m == K.DEMODE || m == K.CONST }
        if (decl == K.FUNC && (m == K.OPERATOR || m == K.UNSAFE || m == K.CONST)) { return true }
        if (m == K.MUT) { return scope != K.ENUM && (scope != K.CLASS || decl == K.PROP) }
        if (m == K.OVERRIDE || m == K.REDEF) { return scope != K.EXTEND }
        if (m == K.OPEN) { return scope == K.CLASS || scope == K.INTERFACE }
        return scope == K.CLASS && m == K.ABSTRACT
    }

    public static func conflict(a: TokenKind, b: TokenKind, decl: TokenKind): Bool {
        conflict(a, b, decl, K.PACKAGE)
    }

    // The compiler checks each new modifier (a) against earlier modifiers (b).
    public static func conflict(a: TokenKind, b: TokenKind, decl: TokenKind, scope: TokenKind): Bool {
        if (a == b || (access(a) && access(b))) { return true }
        if (multiplatform(a) || multiplatform(b)) {
            if (multiplatform(a) && multiplatform(b)) { return true }
            if (scope != K.PACKAGE && scope != K.SENTINEL && scope != K.FOREIGN) { return false }
            let other = if (multiplatform(a)) { b } else { a }
            // On functions only, 'private' does not list a preceding 'specific' as a conflict.
            if (other == K.PRIVATE) { return decl != K.FUNC || b != K.SPECIFIC }
            if (other != K.FOREIGN) { return false }
            return decl == K.LET || decl == K.VAR || decl == K.CONST ||
                (decl == K.FUNC && (a == K.COMMON || b == K.COMMON))
        }
        if (a == K.STATIC || b == K.STATIC) {
            let other = if (a == K.STATIC) { b } else { a }
            if (other == K.OVERRIDE) {
                return a == K.OVERRIDE || decl != K.FUNC || (scope != K.STRUCT && scope != K.ENUM)
            }
            return other == K.OPEN || other == K.OPERATOR || other == K.DEMODE ||
                (other == K.MUT && decl == K.FUNC) || (decl == K.INIT && access(other))
        }
        if (a == K.REDEF || b == K.REDEF) {
            let other = if (a == K.REDEF) { b } else { a }
            return other == K.OVERRIDE || other == K.OPEN || (other == K.OPERATOR && (a == K.REDEF || scope == K.CLASS))
        }
        if (scope == K.CLASS && (a == K.OPEN || b == K.OPEN)) {
            let other = if (a == K.OPEN) { b } else { a }
            return other == K.PRIVATE || other == K.INTERNAL || (decl == K.FUNC && other == K.CONST)
        }
        if (scope == K.STRUCT && decl == K.FUNC && (a == K.MUT || b == K.MUT)) {
            return a == K.CONST || b == K.CONST
        }
        if (a == K.SEALED || b == K.SEALED) {
            let other = if (a == K.SEALED) { b } else { a }
            return access(other) && other != K.PUBLIC
        }
        if (a == K.FOREIGN || b == K.FOREIGN) {
            let other = if (a == K.FOREIGN) { b } else { a }
            if (decl == K.FUNC) { return access(other) || other == K.UNSAFE || other == K.CONST || other == K.EXCLAVE }
            return (decl == K.LET || decl == K.VAR || decl == K.CONST) &&
                (other == K.PUBLIC || other == K.CONST || (a == K.FOREIGN && b == K.UNSAFE))
        }
        return scope == K.PACKAGE && decl == K.FUNC && a == K.EXCLAVE && b == K.ABSTRACT
    }
}

internal class DeclModifiers {
    let rows = ArrayList<Int64>()
    let kinds = HashMap<Int64, K>()
    // Every kind read so far, including a foreign block prefix and invalid modifiers.
    let read = HashSet<Int64>()
    var arkTS = false
    var annotated = false
    var macroInput = false
    var name = 0
    var constructed = false
    var mismatched = false
    func has(kind: K): Bool { kinds.contains(kind.code) }
}

extend ParserCore {
    func localModifier(): Bool {
        if (!options.localMode || k != K.IDENTIFIER || (text() != "demode" && text() != "exclave")) { return false }
        let next = peek(1)
        return next == K.VAR || next == K.LET || next == K.FUNC || next == K.INIT || next == K.CONST || ModifierRules.modifier(next)
    }

    func modifierAhead(): Bool {
        if (TokenSpec.contextual(k) && (peek(1) == K.LPAREN || peek(1) == K.LCURL)) { return false }
        if (k == K.CONST) {
            let next = peek(1)
            return next == K.AT || next == K.CONST || next == K.FUNC || next == K.INIT ||
                (isName(next) && peek(2) == K.LPAREN) ||
                (ModifierRules.modifier(next) && peek(2) != K.ASSIGN && peek(2) != K.COLON)
        }
        if (k == K.FOREIGN && peek(1) == K.LCURL) { return false }
        if (k == K.IDENTIFIER && text() == "platform") {
            let next = peek(1)
            return next == K.FUNC || next == K.LET || next == K.VAR || next == K.CLASS || next == K.STRUCT ||
                next == K.INTERFACE || next == K.ENUM || next == K.PROP || next == K.INIT || next == K.CONST ||
                ModifierRules.modifier(next)
        }
        return ModifierRules.modifier(k) || localModifier()
    }

    func modifiers(mods: DeclModifiers): Unit {
        if (!modifierAhead()) { return }
        start(S.Modifiers)
        while (modifierAhead()) {
            readModifier(mods)
            bump()
        }
        finish()
    }

    // The compiler rejects repeats while reading, before it knows the declaration kind.
    func readModifier(mods: DeclModifiers): Unit {
        if (!mods.read.add(modifierKind(cursor.index).code)) { errorAt(cursor.index, "duplicate modifier") }
        mods.rows.add(cursor.index)
    }

    func checkModifiers(mods: DeclModifiers, scope: K, marker: Int64): Unit {
        // Foreign blocks supply a prefix, not a declaration kind. Check the prefix
        // in source order against each enclosed declaration, without replaying tokens.
        if (k == K.FOREIGN) { readModifier(mods); return }
        if (TokenSpec.contextual(k) && peek(1) == K.LCURL) { return }
        if (k == K.CONST) { readModifier(mods) }
        // The compiler reports disabled multiplatform syntax on the file before checking local scope.
        if (scope == K.FUNC && !options.compileCommon && !options.compilePlatform &&
            (mods.read.contains(K.COMMON.code) || mods.read.contains(K.SPECIFIC.code))) {
            errorAt(0, "multiplatform declarations are disabled")
            return
        }
        let js = hasAnnotation(marker, "JS")
        let seen = mods.kinds
        for (i in mods.rows) {
            let mod = modifierKind(i)
            if ((mod == K.COMMON || mod == K.SPECIFIC) && !seen.contains(mod.code) &&
                !options.compileCommon && !options.compilePlatform) {
                errorAt(i, "multiplatform declarations are disabled")
            }
            if (!ModifierRules.allowed(mod, k, scope)) {
                errorAt(i, "modifier not allowed in this scope")
                continue
            }
            // Only distinct kinds enter this loop, bounded by the modifier vocabulary.
            for ((_, prior) in seen) {
                if (mod == prior || !ModifierRules.conflict(mod, prior, k, scope)) { continue }
                if (mod == K.FOREIGN || prior == K.FOREIGN) {
                    let other = if (mod == K.FOREIGN) { prior } else { mod }
                    if (ModifierRules.access(other) && (js || (k == K.FUNC && mods.arkTS && other != K.PRIVATE))) {
                        continue
                    }
                }
                errorAt(i, "conflicting modifiers")
            }
            seen.add(mod.code, mod)
        }
    }

    private func modifierKind(i: Int64): K {
        if (input.kind(i) != K.IDENTIFIER) { return input.kind(i) }
        if (input.raw(i) == "platform") { return K.SPECIFIC }
        return if (input.raw(i) == "demode") { K.DEMODE } else { K.EXCLAVE }
    }
}
