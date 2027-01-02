package cjsyntax

import std.collection.*

internal func quoteByte(c: UInt8): Bool { c == b'\'' || c == b'"' }

// Bound the decoder to this literal. A malformed token must never consume
// the next token of a macro input, even when that token is another string.
internal func decodeLiteral(input: TokenStream, i: Int64, effects: Bool): Unit {
    let s = input.span(i)
    if (s.begin == s.end || !quoteByte(input.source.text[s.begin])) { return }
    let source = Source(input.source.text[0..s.end], fileID: s.fileID)
    let scanner = Lexer(source, LexOptions(effects: effects), s.begin, 1)
    scanner.literal()
    let result = scanner.stream
    if (!input.original[i].hasValue) { input.cooked.add(i, result.value(0)) }
    if (let Some(parts) <- result.holes.get(0)) { input.holes.add(i, parts) }
    input.diagnostics.add(all: result.diagnostics)
}

extend Lexer {
    private func escape(byteLiteral: Bool): String {
        let start = pos
        pos++
        if (pos == text.size) { diagnose(start, "incomplete escape"); return "" }
        let c = text[pos]
        pos += utfWidth(c)
        if (c == b'u' && at(0) == b'{') {
            pos++
            let first = pos
            var cp = 0u32
            while (hexDigit(at(0)) < 16 && pos - first < 8) {
                cp = (cp << 4) | UInt32(hexDigit(at(0)))
                pos++
            }
            if (pos > first && at(0) == b'}' && cp <= 0x10ffff && (cp < 0xd800 || cp > 0xdfff)) {
                if (byteLiteral && pos - first > 2) { diagnose(start, "too many digits in byte escape") }
                pos++
                return Rune(cp).toString()
            }
            diagnose(start, "invalid Unicode escape")
            return ""
        }
        return match (c) {
            case b't' => "\t"
            case b'b' => "\b"
            case b'r' => "\r"
            case b'n' => "\n"
            case b'f' => "\f"
            case b'v' => "\v"
            case b'0' => "\0"
            case b'\'' | b'"' | b'\\' => text[start + 1..pos]
            case b'$' where !byteLiteral => "$"
            case _ => diagnose(start, "unknown escape"); ""
        }
    }

    private func rawLiteral(): Unit {
        let start = pos
        while (at(0) == b'#') { pos++ }
        let width = pos - start
        let q = at(0)
        if (!quoteByte(q) || width > Int64(UInt32.Max)) {
            if (width > 1) { diagnose(start, "invalid raw string delimiter") }
            stream.add(K.HASH, start, pos)
            return
        }
        pos++
        let begin = pos
        var stop = text.size
        while (pos < text.size) {
            if (text[pos] != q) { pos++; continue }
            let candidate = pos
            pos++
            while (pos <= candidate + width && at(0) == b'#') { pos++ }
            if (pos == candidate + width + 1) { stop = candidate; break }
        }
        if (stop == text.size) { diagnose(start, "unterminated raw string") }
        stream.cooked.add(stream.size, text[begin..stop])
        stream.add(K.MULTILINE_RAW_STRING, start, pos, quoteForm: q, delimiter: UInt32(width))
    }

    private func hole(multiline: Bool): Unit {
        let start = pos
        pos += 2
        if (depth >= 128) { diagnose(start, "interpolation nesting limit"); return }
        let inner = Lexer(stream.source, options, pos, depth + 1)
        let tokens = inner.run()
        pos = inner.pos
        if (!multiline && (text[start..pos].contains("\n") || text[start..pos].contains("\r"))) {
            diagnose(start, "newline in single-line interpolation")
        }
        if (at(0) == b'}') { pos++ } else { diagnose(start, "unterminated interpolation") }
        if (!stream.holes.contains(stream.size)) { stream.holes.add(stream.size, ArrayList<TokenStream>()) }
        stream.holes[stream.size].add(tokens)
        stream.diagnostics.add(all: tokens.diagnostics)
    }

    func literal(): Unit {
        let start = pos
        let prefix = text[pos]
        if (prefix == b'#') { rawLiteral(); return }
        let character = prefix == b'b' || prefix == b'r'
        let jString = prefix == b'J'
        if (character || jString) { pos++ }
        let q = text[pos]
        let multi = quoteByte(prefix) && at(1) == q && at(2) == q
        let width = if (multi) { 3 } else { 1 }
        pos += width
        if (multi) {
            if (!newline(at(0))) { diagnose(start, "expected newline after triple quote") }
            else { pos += if (at(0) == 13 && at(1) == 10) { 2 } else { 1 } }
        }
        var from = pos
        var count = 0
        let decoded = StringBuilder()
        var closed = false
        while (pos < text.size) {
            let c = text[pos]
            if (c == q && (!multi || (at(1) == q && at(2) == q))) { closed = true; break }
            if (!multi && newline(c)) { break }
            if (c == b'\\') {
                decoded.append(text[from..pos])
                decoded.append(escape(prefix == b'b'))
                from = pos
            } else if (!character && !jString && c == b'$' && at(1) == b'{') {
                hole(multi)
            } else {
                if (prefix == b'b' && c >= 128) { diagnose(start, "non-ASCII byte") }
                pos += utfWidth(c)
            }
            count++
        }
        decoded.append(text[from..pos])
        if (closed) { pos += width } else { diagnose(start, "unterminated literal") }
        if (character && count != 1) { diagnose(start, "expected one character") }
        let k = if (multi) { K.MULTILINE_STRING } else if (jString) { K.JSTRING_LITERAL }
            else if (prefix == b'r') { K.RUNE_LITERAL } else if (prefix == b'b') { K.RUNE_BYTE_LITERAL }
            else { K.STRING_LITERAL }
        stream.cooked.add(stream.size, decoded.toString())
        stream.add(k, start, pos, quoteForm: q, delimiter: UInt32(width))
    }
}
