package cjsyntax

extend Lexer {
    func comment(): Unit {
        let start = pos
        pos += 2
        if (text[start + 1] == b'/') {
            while (pos < text.size && !newline(text[pos])) { pos++ }
        } else {
            var level = 1
            while (pos < text.size && level > 0) {
                if (text[pos] == b'/' && at(1) == b'*') { level++; pos += 2 }
                else if (text[pos] == b'*' && at(1) == b'/') { level--; pos += 2 }
                else { pos++ }
            }
            if (level > 0) { diagnose(start, "unterminated block comment") }
        }
        stream.add(K.COMMENT, start, pos)
    }
}
