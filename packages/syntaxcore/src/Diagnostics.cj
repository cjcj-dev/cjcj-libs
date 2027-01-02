package cjsyntax

public struct Diagnostic {
    public let span: Span
    public let message: String
    public init(span: Span, message: String) {
        this.span = span
        this.message = message
    }
}
