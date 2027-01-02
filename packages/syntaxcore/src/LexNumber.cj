package cjsyntax

internal func digit(c: UInt8): Bool { c >= b'0' && c <= b'9' }
internal func hexDigit(c: UInt8): Int64 {
    if (digit(c)) { return Int64(c) - 48 }
    if (c >= b'a' && c <= b'f') { return Int64(c) - 87 }
    if (c >= b'A' && c <= b'F') { return Int64(c) - 55 }
    return 16
}

extend Lexer {
    private func digits(base: Int64): Bool {
        var found = false
        while (pos < text.size) {
            if (hexDigit(text[pos]) < base) { found = true }
            else if (text[pos] != b'_') { break }
            pos++
        }
        return found
    }

    func number(): Unit {
        let start = pos
        var base = 10
        if (text[pos] == b'0') {
            base = match (at(1)) {
                case b'x' | b'X' => 16
                case b'o' | b'O' => 8
                case b'b' | b'B' => 2
                case _ => 10
            }
            if (base != 10) { pos += 2 }
        }
        if (base != 10 && at(0) == b'_') { diagnose(start, "expected digit after base prefix") }
        var found = digits(base)
        if (base == 10 && text[start] == b'0') {
            var n = start + 1
            while (n < pos && text[n] == b'_') { n++ }
            if (n < pos) { diagnose(start, "decimal literal cannot start with zero") }
        }
        var floating = false
        if (at(0) == b'.' && digit(at(1)) && (base == 2 || base == 8)) {
            diagnose(start, "unexpected fraction after non-decimal integer")
        }
        if (at(0) == b'.' && hexDigit(at(1)) < base && (base == 10 || base == 16)) {
            let dot = pos
            pos++
            let fraction = digits(base)
            if (base == 16 && at(0) != b'p' && at(0) != b'P') {
                // In 0x1.abs() the 'a' is a hex digit but begins a member.
                if (digit(text[dot + 1])) { diagnose(start, "hexadecimal fraction requires exponent") }
                pos = dot
            }
            else { floating = true; found = found || fraction }
        }
        if (!found) { diagnose(start, "expected digit") }
        if ((base == 10 && (at(0) == b'e' || at(0) == b'E')) ||
            (base == 16 && (at(0) == b'p' || at(0) == b'P'))) {
            floating = true
            pos++
            if (at(0) == b'-') { pos++ }
            if (at(0) == b'_') { diagnose(start, "expected digit after exponent") }
            if (!digits(10)) { diagnose(start, "expected exponent digits") }
        }
        if (asciiStart(at(0)) || digit(at(0))) {
            let suffix = pos
            let tag = text[pos]
            pos++
            while (asciiStart(at(0)) || digit(at(0))) { pos++ }
            let bits = text[suffix + 1..pos]
            if ((floating && (base != 10 || tag != b'f')) || (!floating && tag != b'i' && tag != b'u') ||
                (bits != "16" && bits != "32" && bits != "64" && (floating || bits != "8"))) {
                diagnose(suffix, "invalid numeric suffix")
            }
        }
        if (floating && at(0) == b'.' && digit(at(1))) { diagnose(start, "multiple decimal points") }
        stream.add(if (floating) { K.FLOAT_LITERAL } else { K.INTEGER_LITERAL }, start, pos)
    }
}
