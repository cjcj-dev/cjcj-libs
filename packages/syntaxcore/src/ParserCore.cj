package cjsyntax

import std.collection.*

public func parse(input: TokenStream, entry: EntryPoint, options!: ParserOptions = ParserOptions()): ParseResult {
    ParserCore(input, options).run(entry)
}

public func parseTokens(tokens: Array<Token>, entry: EntryPoint, options!: ParserOptions = ParserOptions()): ParseResult {
    let input = TokenLayout.refreshPos(tokens)
    for (i in 0..input.size) {
        if (input.kind(i) == K.END) { break }
        if (let Some(parts) <- tokens[i].holes) {
            if (parts.size > 0) { input.holes.add(i, ArrayList<TokenStream>(parts)) }
        } else if (tokens[i].kind == K.STRING_LITERAL || tokens[i].kind == K.MULTILINE_STRING) {
            decodeLiteral(input, i, options.effects)
        }
    }
    return parse(input, entry, options: options)
}

public func parseText(source: Source, entry: EntryPoint, options!: ParserOptions = ParserOptions()): ParseResult {
    parse(lex(source, LexOptions(effects: options.effects)), entry, options: options)
}

public class ParserCore {
    let input: TokenStream
    let cursor: TokenCursor
    let options: ParserOptions
    let events: ArrayList<ParseEvent>
    let errors = ArrayList<Diagnostic>()
    let children = ArrayList<ParseResult>()
    var emitted = 0
    var depth = 0
    var trailing = true
    // Macros in expanded nodes are custom annotations.
    var expanding = false

    public init(input: TokenStream, options: ParserOptions) {
        this.input = input
        this.options = options
        cursor = TokenCursor(input, startFrom: options.startFrom)
        events = ArrayList<ParseEvent>(input.size * 2)
        if (options.startFrom > 0) { emitted = cursor.index }
        errors.add(all: input.diagnostics)
    }

    prop k: K { get() { cursor.kind } }
    prop nl: Bool { get() { cursor.newlineBefore } }
    func text(): String { input.raw(cursor.index) }
    func peekIndex(n: Int64): Int64 {
        var i = cursor.index
        for (_ in 0..n) {
            if (input.kind(i) == K.END) { break }
            i++
            while (TokenSpec.trivia(input.kind(i))) { i++ }
        }
        return i
    }
    func peek(n: Int64): K { input.kind(peekIndex(n)) }
    func start(node: S): Int64 {
        let m = events.size
        events.add(ParseEvent(EventKind.StartNode, node, cursor.index))
        return m
    }
    func retag(m: Int64, node: S): Unit {
        events[m] = ParseEvent(EventKind.StartNode, node, events[m].index)
    }
    func finish(): Unit { events.add(ParseEvent(EventKind.FinishNode, S.Invalid, cursor.index)) }

    // Pratt parents are discovered after the left operand. Only link markers
    // owned by this production, never markers preceding a speculative probe.
    func precede(child: Int64, node: S): Int64 {
        let m = events.size
        var left = events[child]
        left.parent = Int32(m)
        events[child] = left
        var outer = ParseEvent(EventKind.StartNode, node, left.index)
        outer.linked = true
        events.add(outer)
        return m
    }

    func orderedEvents(): Array<ParseEvent> {
        let result = Array<ParseEvent>(events.size, repeat: ParseEvent(EventKind.FinishNode, S.Invalid, 0))
        var out = 0
        for (i in 0..events.size) {
            let e = events[i]
            if (e.linked) { continue }
            var link = Int64(e.parent)
            while (link >= 0) { out++; link = Int64(events[link].parent) }
            result[out] = e
            var dest = out
            link = Int64(e.parent)
            while (link >= 0) {
                dest--
                result[dest] = events[link]
                link = Int64(events[link].parent)
            }
            out++
        }
        return result
    }

    func emitRows(until: Int64): Unit {
        while (emitted < until) {
            events.add(ParseEvent(EventKind.Token, S.Invalid, emitted, tokenKind: input.kind(emitted)))
            emitted++
        }
    }
    func eat(expected: K): Bool {
        let i = cursor.index
        let offset = cursor.part
        let first = k
        if (!cursor.take(expected)) { return false }
        emitRows(i)
        if (cursor.index > i + 1 && !TokenSpec.trivia(input.kind(i + 1))) {
            // The operator spans several structured tokens. Emit each once.
            events.add(ParseEvent(EventKind.Token, S.Invalid, i, tokenKind: first, offset: offset))
            emitted = i + 1
            emitRows(cursor.index)
            return true
        }
        events.add(ParseEvent(EventKind.Token, S.Invalid, i, tokenKind: expected, offset: offset))
        emitted = i + 1
        return true
    }
    func bump(): Unit { if (k != K.END) { eat(k) } }
}

extend ParserCore {
    public func run(entry: EntryPoint): ParseResult {
        start(S.Root)
        for (i in 0..errors.size) { events.add(ParseEvent(EventKind.Error, S.Invalid, i)) }
        if (options.startFrom < 0 || (options.startFrom > 0 && k == K.END)) { error("invalid fragment start") }
        match (entry) {
            case File => file()
            case Declaration => declaration(headerAllowed: true, importsAllowed: true)
            case Expression => expr(0); eat(K.SEMI)
            case Fragment => fragment()
            case Type => parseType()
            case Pattern => pattern()
            case Statement => statement()
            case Parameter => parameter(false)
            case PrimaryConstructor => specialMember(false)
            case PropertyMember => specialMember(true)
            case Annotation => annotation()
            case AnnotationArguments => annotationArgs()
            case MacroNodes => macroNodes()
        }
        emitRows(cursor.index)
        finish()
        return ParseResult(this)
    }
}
