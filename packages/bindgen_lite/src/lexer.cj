package bindgen_lite

import std.collection.ArrayList

private func letter(c: Rune): Bool {
    (c >= r'a' && c <= r'z') || (c >= r'A' && c <= r'Z') || c == r'_'
}

private func wordChar(c: Rune): Bool {
    letter(c) || (c >= r'0' && c <= r'9')
}

internal func identifier(s: String): Bool {
    let chars = s.toRuneArray()
    if (chars.isEmpty() || !letter(chars[0]) || s == "_") {
        return false
    }
    for (c in chars) {
        if (!wordChar(c)) {
            return false
        }
    }
    return true
}

// C names must survive Cangjie's parser without changing their linker names.
internal func cjName(name: String): String {
    let keywords = " as break case catch class const continue do else enum extend false finally for foreign func " +
        "if import in init interface is let macro main match mut open operator override package private prop " +
        "protected public quote redef return sealed spawn static struct super synchronized this throw true try " +
        "type unsafe var where while abstract internal Rune Bool String Unit Int8 Int16 Int32 Int64 IntNative " +
        "UInt8 UInt16 UInt32 UInt64 UIntNative Float16 Float32 Float64 Nothing This VArray "
    if (keywords.contains(" ${name} ")) {
        "`${name}`"
    } else {
        name
    }
}

// Keep newlines for preprocessor directives. Quoted text is one token, so
// delimiters and comment markers inside string constants are never structural.
internal func tokenize(header: String): Array<String> {
    let source = header.replace("\r\n", "\n").replace("\\\n", "").toRuneArray()
    let tokens = ArrayList<String>()
    var i = 0
    while (i < source.size) {
        let start = i
        let c = source[i]
        i++
        if (c == r' ' || c == r'\t' || c == r'\r') {
            continue
        }
        if (c == r'/' && i < source.size && source[i] == r'/') {
            while (i < source.size && source[i] != r'\n') {
                i++
            }
            continue
        }
        if (c == r'/' && i < source.size && source[i] == r'*') {
            i++
            while (i + 1 < source.size && !(source[i] == r'*' && source[i + 1] == r'/')) {
                i++
            }
            if (i + 1 >= source.size) {
                throw IllegalArgumentException("Unterminated block comment")
            }
            i += 2
            continue
        }
        if (wordChar(c)) {
            while (i < source.size && wordChar(source[i])) {
                i++
            }
        } else if (c == r'"' || c == r'\'') {
            while (i < source.size && source[i] != c && source[i] != r'\n') {
                if (source[i] == r'\\') {
                    i++
                }
                i++
            }
            if (i >= source.size || source[i] != c) {
                throw IllegalArgumentException("Unterminated C literal")
            }
            i++
        }
        tokens.add(String(source[start..i]))
    }
    return tokens.toArray()
}
