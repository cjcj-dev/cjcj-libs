package cjsyntax

public struct OperatorTable {
    public static func assignment(k: TokenKind): Bool { k.code >= K.ASSIGN.code && k.code <= K.RSHIFT_ASSIGN.code }
    public static func precedence(k: TokenKind): Int64 { specs[k.code].precedence }
    public static func rightAssociative(k: TokenKind): Bool { k == K.EXP || k == K.COALESCING }
    public static func nonAssociative(k: TokenKind): Bool {
        let p = precedence(k)
        return assignment(k) || p == precedence(K.RANGEOP) || p == precedence(K.EQUAL) || p == precedence(K.LT)
    }
}
