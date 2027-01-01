package shlex

import std.collection.ArrayList

// A quoted empty word and a backslash-newline both contribute zero characters.
// Only the former starts a word.
// With `comments: false` an unquoted `#` is an ordinary character.
public func split(line: String, comments!: Bool = true): ?Array<String> {
    if (line.contains("\0")) {
        return None
    }
    let input = line.toRuneArray()
    let args = ArrayList<String>()
    let word = StringBuilder()
    var started = false
    var delimiter = r'\0'
    var i = 0
    while (i < input.size) {
        let c = input[i]
        i++
        if (delimiter != r'\0' && c == delimiter) {
            delimiter = r'\0'
            continue
        }
        if (c == r'\\' && delimiter != r'\'') {
            if (i == input.size) {
                return None
            }
            let next = input[i]
            i++
            if (next == r'\n') {
                continue
            }
            if (delimiter == r'"' && next != r'$' && next != r'`' && next != r'"' && next != r'\\') {
                word.append(r'\\')
            }
            word.append(next)
        } else if (delimiter != r'\0') {
            word.append(c)
        } else if (c == r'\'' || c == r'"') {
            delimiter = c
        } else if (comments && c == r'#' && !started) {
            while (i < input.size && input[i] != r'\n') {
                i++
            }
            continue
        } else if (c == r' ' || c == r'\t' || c == r'\n') {
            if (started) {
                args.add(word.toString())
                word.reset()
                started = false
            }
            continue
        } else {
            word.append(c)
        }
        started = true
    }
    if (delimiter != r'\0') {
        return None
    }
    if (started) {
        args.add(word.toString())
    }
    return args.toArray()
}

private func safeWord(arg: String): Bool {
    for (c in arg.toRuneArray()) {
        if (!(c >= r'a' && c <= r'z') && !(c >= r'A' && c <= r'Z') && !(c >= r'0' && c <= r'9') &&
            !"_@%+=:,./-".contains(c.toString())) {
            return false
        }
    }
    return !arg.isEmpty()
}

public func tryQuote(arg: String): ?String {
    if (arg.contains("\0")) {
        return None
    }
    if (safeWord(arg)) {
        return arg
    }
    return "'" + arg.replace("'", "'\\''") + "'"
}

public func `quote`(arg: String): String {
    return tryQuote(arg) ?? throw IllegalArgumentException("An argument cannot contain NUL")
}

public func tryJoin(args: Array<String>): ?String {
    let words = ArrayList<String>()
    for (arg in args) {
        let quoted = tryQuote(arg) ?? return None
        words.add(quoted)
    }
    return String.join(words.toArray(), delimiter: " ")
}

/** Inverse of `joinWindows` for argument lists, rejecting NUL and unmatched quotes. */
public func splitWindows(line: String): ?Array<String> {
    if (line.contains("\0")) {
        return None
    }
    let args = ArrayList<String>()
    let word = StringBuilder()
    var quoted = false
    var started = false
    var slashes = 0
    for (c in line.toRuneArray()) {
        if (c == r'\\') {
            slashes++
            started = true
            continue
        }
        // Only a run immediately before a quote encodes pairs of backslashes.
        let count = if (c == r'"') { slashes / 2 } else { slashes }
        for (_ in 0..count) {
            word.append(r'\\')
        }
        if (c == r'"' && slashes % 2 == 0) {
            quoted = !quoted
        } else if (!quoted && (c == r' ' || c == r'\t')) {
            if (started) {
                args.add(word.toString())
                word.reset()
            }
            slashes = 0
            started = false
            continue
        } else {
            word.append(c)
        }
        slashes = 0
        started = true
    }
    if (quoted) {
        return None
    }
    for (_ in 0..slashes) {
        word.append(r'\\')
    }
    if (started) {
        args.add(word.toString())
    }
    args.toArray()
}

// Quote one non-program argument for CommandLineToArgvW (no cmd.exe layer).
public func quoteWindows(arg: String): String {
    if (arg.contains("\0")) {
        throw IllegalArgumentException("An argument cannot contain NUL")
    }
    if (!arg.isEmpty() && !arg.contains(" ") && !arg.contains("\t") && !arg.contains("\"")) {
        return arg
    }
    let word = StringBuilder()
    word.append(r'"')
    var slashes = 0
    for (c in arg.toRuneArray()) {
        if (c == r'\\') {
            slashes++
        } else {
            // Before a literal quote, 2n+1 backslashes decode to n and a quote.
            let count = if (c == r'"') {
                slashes * 2 + 1
            } else {
                slashes
            }
            for (_ in 0..count) {
                word.append(r'\\')
            }
            slashes = 0
            word.append(c)
        }
    }
    for (_ in 0..(slashes * 2)) {
        word.append(r'\\')
    }
    word.append(r'"')
    return word.toString()
}

// Join the arguments that follow the program name; argv[0] has other quoting rules.
public func joinWindows(args: Array<String>): String {
    let words = ArrayList<String>()
    for (arg in args) {
        words.add(quoteWindows(arg))
    }
    return String.join(words.toArray(), delimiter: " ")
}
