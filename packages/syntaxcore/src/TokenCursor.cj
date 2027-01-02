package cjsyntax

public struct CursorState {
    public let index: Int64
    public let offset: Int64
    public let newlineBefore: Bool
    internal init(index: Int64, offset: Int64, newlineBefore: Bool) {
        this.index = index
        this.offset = offset
        this.newlineBefore = newlineBefore
    }
}

public class TokenCursor {
    public let stream: TokenStream
    internal var row = 0
    internal var part = 0
    internal var lineBreak = false
    private var current = K.END
    public init(stream: TokenStream, startFrom!: Int64 = 0) {
        this.stream = stream
        while (row + 1 < stream.size && stream.ordinal(row) < startFrom) { row++ }
        skipTrivia()
    }

    private func skipTrivia(): Unit {
        current = stream.kind(row)
        while (TokenSpec.trivia(current)) {
            if (current == K.NL) { lineBreak = true }
            row++
            current = stream.kind(row)
        }
    }

    public func checkpoint(): CursorState { CursorState(row, part, lineBreak) }
    public func rollback(state: CursorState): Unit {
        row = state.index
        part = state.offset
        lineBreak = state.newlineBefore
        current = stream.kind(row)
    }
    public prop index: Int64 { get() { row } }
    public prop ordinal: Int64 { get() { stream.ordinal(row) } }
    public prop newlineBefore: Bool { get() { lineBreak } }
    public prop kind: TokenKind {
        get() {
            let k = current
            if (part == 0) { return k }
            if (k == K.RSHIFT_ASSIGN && part == 1) { return K.GE }
            if (k == K.RSHIFT || k == K.DOUBLE_ARROW) { return K.GT }
            if (k == K.COALESCING) { return K.QUEST }
            if (k == K.BACKARROW) { return K.SUB }
            return K.ASSIGN
        }
    }
    public prop span: Span {
        get() {
            let s = stream.span(row)
            Span(s.fileID, s.begin + part, s.end)
        }
    }

    public func advance(): Unit {
        if (current == K.END) { return }
        row++
        lineBreak = false
        part = 0
        skipTrivia()
    }

    private func adjacent(i: Int64): Bool {
        if (i + 1 >= stream.size) { return false }
        let a = stream.origin(i)
        let b = stream.origin(i + 1)
        return a.fileID == b.fileID && a.end == b.begin
    }

    // Macro input can arrive pre-split. Check original adjacency, not the
    // whitespace inserted when rendering, and never change the input rows.
    public func combinedKind(): TokenKind {
        let a = kind
        if (a != K.GT && a != K.QUEST && a != K.LT && a != K.ASSIGN) { return a }
        if (part == 0 && stream.original.size == 0) { return a }
        if (!adjacent(row)) { return a }
        let b = stream.kind(row + 1)
        if (a == K.GT && b == K.GT) {
            if (adjacent(row + 1) && stream.kind(row + 2) == K.ASSIGN) { return K.RSHIFT_ASSIGN }
            return K.RSHIFT
        }
        if (a == K.GT && b == K.ASSIGN) { return K.GE }
        if (a == K.QUEST && b == K.QUEST) { return K.COALESCING }
        if (a == K.LT && b == K.SUB) { return K.BACKARROW }
        if (a == K.ASSIGN && b == K.GT) { return K.DOUBLE_ARROW }
        return a
    }

    public func take(expected: TokenKind): Bool {
        let k = kind
        if (k == expected) { advance(); return true }
        if ((expected == K.GT && (k == K.RSHIFT_ASSIGN || k == K.GE || k == K.RSHIFT)) ||
            (expected == K.QUEST && k == K.COALESCING) || (expected == K.ASSIGN && k == K.DOUBLE_ARROW) ||
            (expected == K.LT && k == K.BACKARROW) || (expected == K.NOT && k == K.NOTEQ)) {
            part++
            lineBreak = false
            return true
        }
        if (expected == combinedKind()) {
            advance()
            advance()
            if (expected == K.RSHIFT_ASSIGN) { advance() }
            return true
        }
        return false
    }
}
