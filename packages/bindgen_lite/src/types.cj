package bindgen_lite

import std.collection.{ArrayList, HashMap}

private func scalar(name: String, windows: Bool): ?String {
    match (name) {
        case "void" => "Unit"
        case "bool" | "_Bool" => "Bool"
        case "int8_t" | "char" | "signed char" => "Int8"
        case "uint8_t" | "unsigned char" => "UInt8"
        case "int16_t" | "short" | "short int" | "signed short" | "signed short int" => "Int16"
        case "uint16_t" | "unsigned short" | "unsigned short int" => "UInt16"
        case "int32_t" | "int" | "signed" | "signed int" => "Int32"
        case "uint32_t" | "unsigned" | "unsigned int" => "UInt32"
        case "long" | "long int" | "signed long" | "signed long int" =>
            if (windows) {
                "Int32"
            } else {
                "IntNative"
            }
        case "unsigned long" | "unsigned long int" =>
            if (windows) {
                "UInt32"
            } else {
                "UIntNative"
            }
        case "int64_t" | "long long" | "long long int" | "signed long long" | "signed long long int" => "Int64"
        case "uint64_t" | "unsigned long long" | "unsigned long long int" => "UInt64"
        case "size_t" | "uintptr_t" => "UIntNative"
        case "intptr_t" | "ptrdiff_t" | "ssize_t" => "IntNative"
        case "float" => "Float32"
        case "double" => "Float64"
        case _ => None
    }
}

internal class Types {
    let aliases = HashMap<String, String>()
    let windows: Bool

    init(target: String) {
        windows = target.contains("-windows") || target.contains("-mingw") || target.contains("-win32")
    }

    func resolve(tokens: Array<String>): ?String {
        let words = ArrayList<String>()
        var depth = 0
        for (word in tokens) {
            match (word) {
                case "const" | "restrict" | "volatile" | "__restrict" => continue
                case "*" => depth++
                case _ =>
                    if (depth != 0 || !identifier(word)) {
                        return None
                    }
                    words.add(word)
            }
        }
        let name = String.join(words.toArray(), delimiter: " ")
        var kind = aliases.get(name) ?? scalar(name, windows) ?? return None
        if (name == "char" && depth > 0) {
            kind = "CString"
            depth--
        }
        for (_ in 0..depth) {
            kind = "CPointer<${kind}>"
        }
        return kind
    }

    // A complete type (e.g. unsigned long) is an unnamed parameter.
    private func parameter(tokens: Array<String>, index: Int64): ?String {
        var name = "arg${index}"
        if (tokens.isEmpty()) {
            return None
        }
        let kind = if (let Some(full) <- resolve(tokens)) {
            full
        } else {
            let last = tokens.size - 1
            if (!identifier(tokens[last])) {
                return None
            }
            name = cjName(tokens[last])
            resolve(tokens[..last]) ?? return None
        }
        if (kind == "Unit") {
            return None
        }
        return "${name}: ${kind}"
    }

    func prototype(tokens: Array<String>): ?(String, String) {
        let end = tokens.size - 1
        if (tokens[end] != ")") {
            return None
        }
        var openIndex = 0
        while (openIndex < end && tokens[openIndex] != "(") {
            openIndex++
        }
        if (openIndex < 2 || openIndex >= end) {
            return None
        }
        let name = tokens[openIndex - 1]
        if (!identifier(name)) {
            return None
        }
        let kind = resolve(tokens[..openIndex - 1]) ?? return None
        let args = ArrayList<String>()
        var start = openIndex + 1
        if (start < end && !(start + 1 == end && tokens[start] == "void")) {
            for (i in start..=end) {
                if (i < end && tokens[i] != ",") {
                    continue
                }
                let param = parameter(tokens[start..i], args.size) ?? return None
                args.add(param)
                start = i + 1
            }
        }
        let params = String.join(args.toArray(), delimiter: ", ")
        return (name, "foreign func ${cjName(name)}(${params}): ${kind}")
    }
}
