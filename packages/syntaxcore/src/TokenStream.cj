package cjsyntax

import std.collection.*

// Import format for macro tokens. The original span need not be in the
// rendered buffer (a single expansion may refer to several source files).
public struct Token {
    public let kind: TokenKind
    public let raw: String
    public let value: String
    public let origin: Span
    public let quoteForm: UInt8
    public let delimiter: UInt32
    public let ordinal: Int64
    public let holes: ?Array<TokenStream>
    internal let hasValue: Bool
    public init(kind: TokenKind, raw: String, value!: ?String = None, origin!: Span = Span(0, 0, 0),
        quoteForm!: UInt8 = 0, delimiter!: UInt32 = 0, ordinal!: Int64 = -1, holes!: ?Array<TokenStream> = None) {
        this.kind = kind
        this.raw = raw
        this.value = value ?? raw
        this.hasValue = value.isSome()
        this.holes = holes
        this.origin = origin
        this.quoteForm = quoteForm
        this.delimiter = delimiter
        this.ordinal = ordinal
    }
}

internal struct Row {
    let begin: Int64
    let end: Int64
    let ordinal: Int64
    let delimiter: UInt32
    let kind: K
    let quoteForm: UInt8
    init(begin: Int64, end: Int64, ordinal: Int64, kind: K, delimiter: UInt32, quoteForm: UInt8) {
        this.begin = begin
        this.end = end
        this.ordinal = ordinal
        this.kind = kind
        this.delimiter = delimiter
        this.quoteForm = quoteForm
    }
}

public class TokenStream {
    public let source: Source
    public let diagnostics = ArrayList<Diagnostic>()
    internal let rows: ArrayList<Row>
    internal let cooked = HashMap<Int64, String>()
    internal let holes = HashMap<Int64, ArrayList<TokenStream>>()
    internal var original = Array<Token>()
    internal var next = 0

    internal init(source: Source, capacity: Int64) {
        this.source = source
        rows = ArrayList<Row>(capacity)
    }

    internal func add(k: K, start: Int64, stop: Int64, delimiter!: UInt32 = 0, quoteForm!: UInt8 = 0): Unit {
        rows.add(Row(start, stop, next, k, delimiter, quoteForm))
        // Horizontal whitespace is lossless but not counted by the macro ABI.
        if (k != K.WHITESPACE && k != K.END) { next++ }
    }

    public prop size: Int64 { get() { rows.size } }
    public func kind(i: Int64): TokenKind { rows[i].kind }
    public func ordinal(i: Int64): Int64 { rows[i].ordinal }
    public func span(i: Int64): Span { Span(source.fileID, rows[i].begin, rows[i].end) }
    public func origin(i: Int64): Span { if (i < original.size) { original[i].origin } else { span(i) } }
    public func raw(i: Int64): String { source.text[rows[i].begin..rows[i].end] }
    public func value(i: Int64): String {
        if (let Some(s) <- cooked.get(i)) { return s }
        if (i < original.size) { return original[i].value }
        return raw(i)
    }
    public func token(i: Int64): Token {
        let r = rows[i]
        Token(r.kind, raw(i), value: value(i), origin: origin(i), quoteForm: r.quoteForm, delimiter: r.delimiter,
            ordinal: r.ordinal, holes: interpolations(i))
    }
    public func interpolations(i: Int64): Array<TokenStream> {
        if (let Some(parts) <- holes.get(i)) { return parts.toArray() }
        return Array<TokenStream>()
    }
    public func roundTrip(): String {
        let buf = StringBuilder()
        for (i in 0..size) { buf.append(raw(i)) }
        return buf.toString()
    }
}
