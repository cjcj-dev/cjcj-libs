package cjsyntax

public enum EventKind { StartNode | Token | FinishNode | Missing | Error }

// index addresses a token row, or a diagnostic for Error. The view offset
// disambiguates siblings split out of the same input row.
public struct ParseEvent {
    public let index: Int64
    internal var parent: Int32 = -1
    public let kind: EventKind
    public let node: SyntaxKind
    public let tokenKind: TokenKind
    private let splitOffset: UInt8
    internal var linked = false
    public prop offset: Int64 { get() { Int64(splitOffset) } }
    internal init(kind: EventKind, node: S, index: Int64, tokenKind!: K = K.SENTINEL, offset!: Int64 = 0) {
        this.kind = kind
        this.node = node
        this.index = index
        this.tokenKind = tokenKind
        splitOffset = UInt8(offset)
    }
    public func span(stream: TokenStream): Span {
        let full = stream.span(index)
        let first = full.begin + offset
        let stop = if (tokenKind == stream.kind(index)) { full.end } else { first + TokenSpec.spelling(tokenKind).size }
        return Span(full.fileID, first, stop)
    }
}
