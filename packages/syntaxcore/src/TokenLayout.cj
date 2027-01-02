package cjsyntax

public struct TokenLayout {
    public static func modalPair(a: Token, b: Token): Bool {
        (a.kind == K.BITNOT && b.kind == K.IDENTIFIER && b.raw == "local") ||
            (a.kind == K.IDENTIFIER && a.raw == "local" && (b.kind == K.NOT || b.kind == K.QUEST || b.kind == K.NOTEQ))
    }

    public static func spaceBetween(a: Token, b: Token): Bool {
        let x = a.kind
        let y = b.kind
        if (x == K.WHITESPACE || y == K.WHITESPACE || x == K.NL || y == K.NL || y == K.END ||
            x == K.DOT || x == K.QUEST || x == K.DOLLAR || x == K.LPAREN || x == K.LSQUARE || x == K.AT ||
            x == K.AT_EXCL || x == K.ILLEGAL || y == K.DOT || y == K.COLON || y == K.COMMA || y == K.SEMI ||
            y == K.QUEST || y == K.LPAREN || y == K.RPAREN || y == K.LSQUARE || y == K.RSQUARE) { return false }
        return !(modalPair(a, b) || (x == K.GT && (y == K.GT || y == K.ASSIGN)) ||
            (x == K.IDENTIFIER && y == K.NOT) || (x == K.BITNOT && y == K.INIT))
    }

    // Layout never determines a token kind. A synthetic gap has no input ordinal.
    public static func refreshPos(input: Array<Token>, fileID!: UInt64 = 0): TokenStream {
        let buf = StringBuilder()
        let starts = Array<Int64>(input.size, repeat: 0)
        for (i in 0..input.size) {
            if (i > 0 && spaceBetween(input[i - 1], input[i])) { buf.append(" ") }
            starts[i] = buf.size
            buf.append(input[i].raw)
            if (input[i].kind == K.END) { break }
        }
        let stream = TokenStream(Source(buf.toString(), fileID: fileID), input.size + 1)
        stream.original = input
        for (i in 0..input.size) {
            let t = input[i]
            let n = if (t.ordinal >= 0) { t.ordinal } else { i }
            stream.rows.add(Row(starts[i], starts[i] + t.raw.size, n, t.kind, t.delimiter, t.quoteForm))
            if (t.kind == K.END) { return stream }
            stream.next = n + 1
        }
        stream.add(K.END, buf.size, buf.size)
        return stream
    }
}
