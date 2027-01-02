package cjsyntax

public enum RecoveryStatus { Clean | Recovered }

public class ParseResult {
    public let stream: TokenStream
    public let events: Array<ParseEvent>
    public let diagnostics: Array<Diagnostic>
    public let nextInputOrdinal: Int64
    public let recoveryStatus: RecoveryStatus
    public let interpolations: Array<ParseResult>

    internal init(p: ParserCore) {
        stream = p.input
        events = p.orderedEvents()
        diagnostics = p.errors.toArray()
        nextInputOrdinal = p.cursor.ordinal
        recoveryStatus = if (diagnostics.size == 0) { RecoveryStatus.Clean } else { RecoveryStatus.Recovered }
        interpolations = p.children.toArray()
    }
}
