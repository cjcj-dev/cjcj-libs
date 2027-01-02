package cjsyntax

// The only three-byte suffixes are assignment, ellipsis and !in. Use
// separate pages so even a failed longest-match probe takes constant time.
private const PAGE: Int64 = 128 * 128
private func suffixPage(c: UInt8): Int64 {
    match (c) {
        case b'=' => PAGE
        case b'.' => PAGE * 2
        case b'n' => PAGE * 3
        case _ => 0
    }
}

private func symbolIndex(): Array<K> {
    let index = Array<K>(4 * PAGE, repeat: K.ILLEGAL)
    for (s in specs) {
        let t = s.spelling
        if (t.size == 0 || asciiStart(t[0])) { continue }
        let page = if (t.size == 3) { suffixPage(t[2]) } else { 0 }
        index[page + Int64(t[0]) * 128 + (if (t.size > 1) { Int64(t[1]) } else { 0 })] = s.kind
    }
    return index
}

private let symbols = symbolIndex()

extend Lexer {
    func symbol(): Unit {
        let start = pos
        let base = Int64(text[pos]) * 128
        let second = at(1)
        let third = at(2)
        var k = K.ILLEGAL
        let page = suffixPage(third)
        if (page != 0 && second < 128) {
            k = symbols[page + base + Int64(second)]
            if (k == K.NOT_IN && at(3) != b' ' && !newline(at(3))) { k = K.ILLEGAL }
        }
        if (k != K.ILLEGAL) { pos += 3 }
        else {
            if (second > 0 && second < 128) { k = symbols[base + Int64(second)] }
            if (k == K.ILLEGAL) { k = symbols[base]; pos++ } else { pos += 2 }
        }
        if ((k == K.ADD || k == K.SUB || k == K.MUL || k == K.EXP) && at(0) == b'&') {
            pos++
            if (at(0) == b'=') { pos++ }
            k = K.ILLEGAL
        }
        if (k == K.ILLEGAL && (text[start] != b'\\' || (second != b'$' && second != b'@' &&
            second != b'(' && second != b')'))) { diagnose(start, "unexpected character") }
        stream.add(k, start, pos)
    }
}
