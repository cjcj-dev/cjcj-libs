package cjsyntax

import std.collection.*

internal struct Spec {
    let kind: K
    let spelling: String
    let precedence: Int64
    init(kind: K, spelling: String, precedence: Int64) {
        this.kind = kind
        this.spelling = spelling
        this.precedence = precedence
    }
}

internal let specs = [
    Spec(K.DOT, ".", 0),
    Spec(K.COMMA, ",", 0),
    Spec(K.LPAREN, "(", 0),
    Spec(K.RPAREN, ")", 0),
    Spec(K.LSQUARE, "[", 0),
    Spec(K.RSQUARE, "]", 0),
    Spec(K.LCURL, "{", 0),
    Spec(K.RCURL, "}", 0),
    Spec(K.EXP, "**", 16),
    Spec(K.MUL, "*", 15),
    Spec(K.MOD, "%", 15),
    Spec(K.DIV, "/", 15),
    Spec(K.ADD, "+", 14),
    Spec(K.SUB, "-", 14),
    Spec(K.INCR, "++", 0),
    Spec(K.DECR, "--", 0),
    Spec(K.AND, "&&", 5),
    Spec(K.OR, "||", 3),
    Spec(K.COALESCING, "??", 2),
    Spec(K.PIPELINE, "|>", 1),
    Spec(K.COMPOSITION, "~>", 1),
    Spec(K.NOT, "!", 0),
    Spec(K.BITAND, "&", 8),
    Spec(K.BITOR, "|", 6),
    Spec(K.BITXOR, "^", 7),
    Spec(K.BITNOT, "~", 0),
    Spec(K.LSHIFT, "<<", 13),
    Spec(K.RSHIFT, ">>", 13),
    Spec(K.COLON, ":", 0),
    Spec(K.SEMI, ";", 0),
    Spec(K.ASSIGN, "=", 0),
    Spec(K.ADD_ASSIGN, "+=", 0),
    Spec(K.SUB_ASSIGN, "-=", 0),
    Spec(K.MUL_ASSIGN, "*=", 0),
    Spec(K.EXP_ASSIGN, "**=", 0),
    Spec(K.DIV_ASSIGN, "/=", 0),
    Spec(K.MOD_ASSIGN, "%=", 0),
    Spec(K.AND_ASSIGN, "&&=", 0),
    Spec(K.OR_ASSIGN, "||=", 0),
    Spec(K.BITAND_ASSIGN, "&=", 0),
    Spec(K.BITOR_ASSIGN, "|=", 0),
    Spec(K.BITXOR_ASSIGN, "^=", 0),
    Spec(K.LSHIFT_ASSIGN, "<<=", 0),
    Spec(K.RSHIFT_ASSIGN, ">>=", 0),
    Spec(K.ARROW, "->", 0),
    Spec(K.BACKARROW, "<-", 0),
    Spec(K.DOUBLE_ARROW, "=>", 0),
    Spec(K.RANGEOP, "..", 11),
    Spec(K.CLOSEDRANGEOP, "..=", 11),
    Spec(K.ELLIPSIS, "...", 0),
    Spec(K.HASH, "#", 0),
    Spec(K.AT, "@", 0),
    Spec(K.QUEST, "?", 1),
    Spec(K.LT, "<", 10),
    Spec(K.GT, ">", 10),
    Spec(K.LE, "<=", 10),
    Spec(K.GE, ">=", 10),
    Spec(K.IS, "is", 10),
    Spec(K.AS, "as", 10),
    Spec(K.NOTEQ, "!=", 9),
    Spec(K.EQUAL, "==", 9),
    Spec(K.WILDCARD, "_", 0),
    Spec(K.INT8, "Int8", 0),
    Spec(K.INT16, "Int16", 0),
    Spec(K.INT32, "Int32", 0),
    Spec(K.INT64, "Int64", 0),
    Spec(K.INTNATIVE, "IntNative", 0),
    Spec(K.UINT8, "UInt8", 0),
    Spec(K.UINT16, "UInt16", 0),
    Spec(K.UINT32, "UInt32", 0),
    Spec(K.UINT64, "UInt64", 0),
    Spec(K.UINTNATIVE, "UIntNative", 0),
    Spec(K.FLOAT16, "Float16", 0),
    Spec(K.FLOAT32, "Float32", 0),
    Spec(K.FLOAT64, "Float64", 0),
    Spec(K.RUNE, "Rune", 0),
    Spec(K.BOOLEAN, "Bool", 0),
    Spec(K.NOTHING, "Nothing", 0),
    Spec(K.UNIT, "Unit", 0),
    Spec(K.STRUCT, "struct", 0),
    Spec(K.ENUM, "enum", 0),
    Spec(K.VARRAY, "VArray", 0),
    Spec(K.THISTYPE, "This", 0),
    Spec(K.PACKAGE, "package", 0),
    Spec(K.IMPORT, "import", 0),
    Spec(K.CLASS, "class", 0),
    Spec(K.INTERFACE, "interface", 0),
    Spec(K.FUNC, "func", 0),
    Spec(K.MACRO, "macro", 0),
    Spec(K.QUOTE, "quote", 0),
    Spec(K.DOLLAR, "$", 0),
    Spec(K.LET, "let", 0),
    Spec(K.VAR, "var", 0),
    Spec(K.CONST, "const", 0),
    Spec(K.TYPE, "type", 0),
    Spec(K.INIT, "init", 0),
    Spec(K.THIS, "this", 0),
    Spec(K.SUPER, "super", 0),
    Spec(K.IF, "if", 0),
    Spec(K.ELSE, "else", 0),
    Spec(K.CASE, "case", 0),
    Spec(K.TRY, "try", 0),
    Spec(K.CATCH, "catch", 0),
    Spec(K.FINALLY, "finally", 0),
    Spec(K.FOR, "for", 0),
    Spec(K.DO, "do", 0),
    Spec(K.WHILE, "while", 0),
    Spec(K.THROW, "throw", 0),
    Spec(K.RETURN, "return", 0),
    Spec(K.CONTINUE, "continue", 0),
    Spec(K.BREAK, "break", 0),
    Spec(K.IN, "in", 0),
    Spec(K.NOT_IN, "!in", 0),
    Spec(K.MATCH, "match", 0),
    Spec(K.WHERE, "where", 0),
    Spec(K.EXTEND, "extend", 0),
    Spec(K.WITH, "with", 0),
    Spec(K.PROP, "prop", 0),
    Spec(K.STATIC, "static", 0),
    Spec(K.PUBLIC, "public", 0),
    Spec(K.PRIVATE, "private", 0),
    Spec(K.INTERNAL, "internal", 0),
    Spec(K.PROTECTED, "protected", 0),
    Spec(K.OVERRIDE, "override", 0),
    Spec(K.REDEF, "redef", 0),
    Spec(K.ABSTRACT, "abstract", 0),
    Spec(K.SEALED, "sealed", 0),
    Spec(K.OPEN, "open", 0),
    Spec(K.FOREIGN, "foreign", 0),
    Spec(K.INOUT, "inout", 0),
    Spec(K.MUT, "mut", 0),
    Spec(K.UNSAFE, "unsafe", 0),
    Spec(K.OPERATOR, "operator", 0),
    Spec(K.SPAWN, "spawn", 0),
    Spec(K.SYNCHRONIZED, "synchronized", 0),
    Spec(K.UPPERBOUND, "<:", 0),
    Spec(K.MAIN, "main", 0),
    Spec(K.IDENTIFIER, "", 0),
    Spec(K.PACKAGE_IDENTIFIER, "", 0),
    Spec(K.INTEGER_LITERAL, "", 0),
    Spec(K.RUNE_BYTE_LITERAL, "", 0),
    Spec(K.FLOAT_LITERAL, "", 0),
    Spec(K.COMMENT, "", 0),
    Spec(K.NL, "", 0),
    Spec(K.END, "", 0),
    Spec(K.SENTINEL, "", 0),
    Spec(K.RUNE_LITERAL, "", 0),
    Spec(K.STRING_LITERAL, "", 0),
    Spec(K.JSTRING_LITERAL, "", 0),
    Spec(K.MULTILINE_STRING, "", 0),
    Spec(K.MULTILINE_RAW_STRING, "", 0),
    Spec(K.BOOL_LITERAL, "", 0),
    Spec(K.UNIT_LITERAL, "", 0),
    Spec(K.DOLLAR_IDENTIFIER, "", 0),
    Spec(K.ANNOTATION, "", 0),
    Spec(K.AT_EXCL, "@!", 0),
    Spec(K.COMMON, "common", 0),
    Spec(K.SPECIFIC, "specific", 0),
    Spec(K.PERFORM, "perform", 0),
    Spec(K.RESUME, "resume", 0),
    Spec(K.THROWING, "throwing", 0),
    Spec(K.HANDLE, "handle", 0),
    Spec(K.ILLEGAL, "", 0),
    Spec(K.DOUBLE_COLON, "::", 0),
    Spec(K.FEATURES, "features", 0),
    Spec(K.EXCLAVE, "exclave", 0),
    Spec(K.DEMODE, "demode", 0),
    Spec(K.WHITESPACE, "", 0)
]

private func makeKeywords(): HashMap<String, K> {
    let words = HashMap<String, K>()
    for (s in specs) {
        if (s.spelling.size > 0 && asciiStart(s.spelling[0]) && s.kind != K.EXCLAVE && s.kind != K.DEMODE) {
            words.add(s.spelling, s.kind)
        }
    }
    words.add("true", K.BOOL_LITERAL)
    words.add("false", K.BOOL_LITERAL)
    return words
}

private let wordsByName = makeKeywords()

public struct TokenSpec {
    public static func spelling(kind: TokenKind): String { specs[kind.code].spelling }
    public static func fromCode(code: Int64): TokenKind {
        if (code >= 0 && code < specs.size) { specs[code].kind } else { K.ILLEGAL }
    }
    public static func keyword(text: String, effects!: Bool = false): TokenKind {
        let k = wordsByName.get(text) ?? K.IDENTIFIER
        if (!effects && k.code >= K.PERFORM.code && k.code <= K.HANDLE.code) { return K.IDENTIFIER }
        return k
    }
    public static func trivia(k: TokenKind): Bool { k == K.WHITESPACE || k == K.COMMENT || k == K.NL }
    public static func contextual(k: TokenKind): Bool {
        (k.code >= K.PUBLIC.code && k.code <= K.OPEN.code) || k == K.COMMON || k == K.SPECIFIC || k == K.FEATURES
    }
}
