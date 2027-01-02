package cjsyntax

public enum EntryPoint {
    | File | Declaration | Expression | Type | Pattern | Statement | Parameter | PrimaryConstructor
    | PropertyMember | Annotation | AnnotationArguments | MacroNodes | Fragment
}

public struct ParserOptions {
    public let localMode: Bool
    public let effects: Bool
    public let interop: Bool
    public let startFrom: Int64
    public init(localMode!: Bool = true, effects!: Bool = false, interop!: Bool = true, startFrom!: Int64 = 0) {
        this.localMode = localMode
        this.effects = effects
        this.interop = interop
        this.startFrom = startFrom
    }
}
