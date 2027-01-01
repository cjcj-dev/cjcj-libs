package bindgen_lite

import std.convert.*
import std.collection.{ArrayList, HashMap}

// The first item is the decimal value, the second is its Cangjie type.
private func integer(tokens: Array<String>): ?(String, String) {
    var start = 0
    var end = tokens.size
    while (end - start >= 2 && tokens[start] == "(" && tokens[end - 1] == ")") {
        start++
        end--
    }
    if (start == end) {
        return None
    }
    let negative = tokens[start] == "-"
    if (negative || tokens[start] == "+") {
        start++
    }
    if (end - start != 1) {
        return None
    }
    let literal = tokens[start].toAsciiLower()
    var digits = literal.trimEnd("ul")
    let suffix = literal[digits.size..]
    match (suffix) {
        case "" | "l" | "ll" | "u" | "ul" | "ull" | "lu" | "llu" => ()
        case _ => return None
    }
    var radix = 10
    if (digits.startsWith("0x")) {
        radix = 16
        digits = digits[2..]
    } else if (digits.startsWith("0b")) {
        radix = 2
        digits = digits[2..]
    } else if (digits.startsWith("0")) {
        radix = 8
    }
    if (digits.isEmpty() || digits.contains("_")) {
        return None
    }
    let value = UInt64.tryParse(digits, radix: radix) ?? return None
    if (negative) {
        if (suffix.contains("u") || value > 9223372036854775808) {
            return None
        }
        return ("-" + value.toString(), "Int64")
    }
    let kind = if (suffix.contains("u") || value > 9223372036854775807) {
        "UInt64"
    } else {
        "Int64"
    }
    return (value.toString(), kind)
}

private func stringLiteral(tokens: Array<String>): ?String {
    let value = StringBuilder()
    value.append(r'"')
    for (token in tokens) {
        if (!token.startsWith("\"")) {
            return None
        }
        let chars = token.toRuneArray()
        var i = 1
        while (i < chars.size - 1) {
            let c = chars[i]
            i++
            if (c == r'\\') {
                let escape = chars[i]
                i++
                match (escape) {
                    case r'\\' | r'"' | r'n' | r'r' | r't' | r'0' =>
                        value.append(r'\\')
                        value.append(escape)
                    case r'\'' | r'?' => value.append(escape)
                    case _ => return None
                }
            } else {
                if (c == r'$') {
                    value.append(r'\\')
                }
                value.append(c)
            }
        }
    }
    value.append(r'"')
    return value.toString()
}

internal func define(tokens: Array<String>): ?(String, String) {
    if (tokens.size < 3 || tokens[0] != "define" || !identifier(tokens[1])) {
        return None
    }
    let name = tokens[1]
    var body = tokens[2..]
    while (body.size >= 2 && body[0] == "(" && body[body.size - 1] == ")") {
        body = body[1..body.size - 1]
    }
    if (body.isEmpty()) {
        return None
    }
    if (let Some((value, kind)) <- integer(body)) {
        return (name, "public const ${cjName(name)}: ${kind} = ${value}")
    }
    if (let Some(value) <- stringLiteral(body)) {
        return (name, "public const ${cjName(name)}: String = ${value}")
    }
    return None
}

// Refuse an unsupported initializer rather than shifting subsequent values.
internal func enumerators(body: Array<String>): Array<(String, String)> {
    let values = HashMap<String, Int64>()
    let result = ArrayList<(String, String)>()
    var next = 0
    var start = 0
    for (end in 0..=body.size) {
        if (end < body.size && body[end] != ",") {
            continue
        }
        let item = body[start..end]
        start = end + 1
        if (item.isEmpty() && end == body.size) {
            break
        }
        if (item.isEmpty() || !identifier(item[0])) {
            throw IllegalArgumentException("Invalid enumerator")
        }
        let name = item[0]
        if (item.size > 1) {
            if (item[1] != "=") {
                throw IllegalArgumentException("Expected '=' after ${name}")
            }
            if (item.size == 3 && values.contains(item[2])) {
                next = values[item[2]]
            } else {
                let (value, _) = integer(item[2..]) ?? throw IllegalArgumentException("Unsupported value for ${name}")
                next = Int64.tryParse(value) ?? throw IllegalArgumentException("Enum value out of range")
            }
        }
        if (next < -2147483648 || next > 2147483647) {
            throw IllegalArgumentException("Expected 32-bit C enum")
        }
        values[name] = next
        result.add((name, "public const ${cjName(name)}: Int32 = ${next}"))
        next++
    }
    return result.toArray()
}
