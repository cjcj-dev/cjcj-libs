package cjsyntax

public struct LexOptions {
    public let effects: Bool
    public init(effects!: Bool = false) { this.effects = effects }
}

public func lex(source: Source, options: LexOptions): TokenStream { Lexer(source, options).run() }
public func lex(source: Source): TokenStream { lex(source, LexOptions()) }

public class Lexer {
    let stream: TokenStream
    let text: String
    let options: LexOptions
    let depth: Int64
    var pos: Int64

    public init(source: Source, options: LexOptions) { this(source, options, 0, 0) }
    internal init(source: Source, options: LexOptions, pos: Int64, depth: Int64) {
        this.options = options
        this.pos = pos
        this.depth = depth
        text = source.text
        stream = TokenStream(source, if (depth == 0) { text.size / 3 + 1 } else { 8 })
    }

    func at(delta: Int64): UInt8 { if (pos + delta < text.size) { text[pos + delta] } else { 0 } }
    func diagnose(start: Int64, message: String): Unit {
        stream.diagnostics.add(Diagnostic(Span(stream.source.fileID, start, pos), message))
    }

    public func run(): TokenStream {
        var braces = 0
        while (pos < text.size) {
            if (depth > 0) {
                if (text[pos] == b'}') {
                    if (braces == 0) { break }
                    braces--
                } else if (text[pos] == b'{') { braces++ }
            }
            let scanner = this
            scanner.scan()
        }
        stream.add(K.END, pos, pos)
        return stream
    }

}

extend Lexer {
    func scan(): Unit {
        let start = pos
        let c = text[pos]
        let d = at(1)
        if (space(c)) {
            pos++
            while (pos < text.size && space(text[pos])) { pos++ }
            stream.add(K.WHITESPACE, start, pos)
        } else if (newline(c)) {
            pos += if (c == b'\r' && d == b'\n') { 2 } else { 1 }
            stream.add(K.NL, start, pos)
        } else if (c == b'/' && (d == b'/' || d == b'*')) {
            comment()
        } else if (quoteByte(c) || c == b'#' || (c == b'J' && d == b'"') ||
            (c == b'r' && quoteByte(d)) || (c == b'b' && d == b'\'')) {
            literal()
        } else if (digit(c) || (c == b'.' && digit(d))) {
            number()
        } else if (c == b'`' || identifierStart() || (c == b'$' && (asciiStart(d) || d >= 128 || d == b'`'))) {
            identifier()
        } else if (c >= 128) {
            pos += utfWidth(c)
            if (text[start..pos] == "\u{feff}" && start == 0) { stream.add(K.WHITESPACE, start, pos); return }
            diagnose(start, "invalid identifier start")
            stream.add(K.ILLEGAL, start, pos)
        } else { symbol() }
    }
}

internal func space(c: UInt8): Bool { c == 32 || c == 9 || c == 11 || c == 12 }
internal func newline(c: UInt8): Bool { c == 10 || c == 13 }
