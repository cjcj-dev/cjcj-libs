package cjsyntax

internal struct Checkpoint {
    let cursor: CursorState
    let eventCount: Int64
    let errorCount: Int64
    let childCount: Int64
    let emitted: Int64
    let depth: Int64
    let trailing: Bool
    init(p: ParserCore) {
        cursor = p.cursor.checkpoint()
        eventCount = p.events.size
        errorCount = p.errors.size
        childCount = p.children.size
        emitted = p.emitted
        depth = p.depth
        trailing = p.trailing
    }
}

extend ParserCore {
    func rollback(mark: Checkpoint): Unit {
        cursor.rollback(mark.cursor)
        while (events.size > mark.eventCount) { events.remove(at: events.size - 1) }
        while (errors.size > mark.errorCount) { errors.remove(at: errors.size - 1) }
        while (children.size > mark.childCount) { children.remove(at: children.size - 1) }
        emitted = mark.emitted
        depth = mark.depth
        trailing = mark.trailing
    }

    func error(message: String): Unit {
        events.add(ParseEvent(EventKind.Error, S.Invalid, errors.size))
        errors.add(Diagnostic(cursor.span, message))
    }

    func errorAt(row: Int64, message: String): Unit {
        events.add(ParseEvent(EventKind.Error, S.Invalid, errors.size))
        errors.add(Diagnostic(input.span(row), message))
    }

    func missing(expected: K, message: String): Unit {
        error(message)
        missingToken(expected)
    }

    func missingToken(expected: K): Unit {
        events.add(ParseEvent(EventKind.Missing, S.Invalid, cursor.index, tokenKind: expected, offset: cursor.part))
    }

    func expect(expected: K): Unit {
        if (!eat(expected)) { missing(expected, "expected '" + TokenSpec.spelling(expected) + "'") }
    }

    func progress(before: Int64): Unit {
        if (cursor.index == before && k != K.END) {
            error("unexpected token")
            bump()
        }
    }

    func enter(): Bool {
        if (depth >= 256) {
            error("syntax nesting limit")
            bump()
            return false
        }
        depth++
        return true
    }
}
