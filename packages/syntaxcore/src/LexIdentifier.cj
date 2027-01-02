package cjsyntax

internal func asciiStart(c: UInt8): Bool {
    c == b'_' || (c >= b'A' && c <= b'Z') || (c >= b'a' && c <= b'z')
}

internal func utfWidth(c: UInt8): Int64 {
    if (c < 128) { 1 } else if (c < 224) { 2 } else if (c < 240) { 3 } else { 4 }
}

extend Lexer {
    private func scalar(): UInt32 {
        let width = utfWidth(text[pos])
        var cp = UInt32(text[pos]) & (0x7fu32 >> width)
        for (n in 1..width) { cp = (cp << 6) | UInt32(text[pos + n] & 63) }
        return cp
    }

    func identifierStart(): Bool {
        pos < text.size && (asciiStart(text[pos]) || (text[pos] >= 128 && UnicodeXID.isStart(scalar())))
    }

    private func word(): Unit {
        while (pos < text.size) {
            let c = text[pos]
            if (asciiStart(c) || digit(c)) { pos++ }
            else if (c >= 128 && UnicodeXID.isContinue(scalar())) { pos += utfWidth(c) }
            else { break }
        }
    }

    func identifier(): Unit {
        let start = pos
        let dollar = text[pos] == b'$'
        if (dollar) { pos++ }
        var k = K.IDENTIFIER
        if (at(0) == b'`') {
            pos++
            let begin = pos
            while (true) {
                if (!identifierStart()) { diagnose(pos, "expected identifier in backticks"); break }
                let part = pos
                word()
                if (pos == part + 1 && text[part] == b'_') { diagnose(part, "wildcard in backticks") }
                if (at(0) != b'.' && at(0) != b'-' && at(0) != b' ') { break }
                k = K.PACKAGE_IDENTIFIER
                pos++
            }
            stream.cooked.add(stream.size, text[begin..pos])
            if (at(0) == b'`') { pos++ } else { diagnose(start, "missing closing backtick") }
        } else {
            if (!identifierStart()) { diagnose(start, "expected identifier after dollar") }
            word()
            let begin = if (dollar) { start + 1 } else { start }
            if (pos - begin <= 12) { k = TokenSpec.keyword(text[begin..pos], effects: options.effects) }
            if (dollar && k != K.IDENTIFIER) { diagnose(start, "keyword after dollar") }
        }
        stream.add(if (dollar) { K.DOLLAR_IDENTIFIER } else { k }, start, pos)
    }
}
