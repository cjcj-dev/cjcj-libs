package cjsyntax

public enum EntryPoint {
    | File | Declaration | Expression | Type | Pattern | Statement | Parameter | PrimaryConstructor
    | PropertyMember | Annotation | AnnotationArguments | MacroNodes | Fragment
}

public enum MacroScope {
    | TopLevel | ClassBody | StructBody | InterfaceBody | EnumBody | ExtendBody
    | ForeignBody | Block | Parameters | PrimaryParameters | Expression | Arguments
}

public enum FragmentKind { Auto | Declaration | Expression | Type | Pattern }

public struct ParserOptions {
    public let localMode: Bool
    public let effects: Bool
    public let interop: Bool
    public let startFrom: Int64
    public let compileCommon: Bool
    public let compilePlatform: Bool
    public let macroScope: MacroScope
    public let fragmentKind: FragmentKind
    public init(localMode!: Bool = true, effects!: Bool = false, interop!: Bool = true, startFrom!: Int64 = 0,
        compileCommon!: Bool = false, compilePlatform!: Bool = false, macroScope!: MacroScope = MacroScope.TopLevel,
        fragmentKind!: FragmentKind = FragmentKind.Auto) {
        this.localMode = localMode
        this.effects = effects
        this.interop = interop
        this.startFrom = startFrom
        this.compileCommon = compileCommon
        this.compilePlatform = compilePlatform
        this.macroScope = macroScope
        this.fragmentKind = fragmentKind
    }
}
