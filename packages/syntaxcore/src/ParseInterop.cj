package cjsyntax

internal func interopAnnotation(s: String): Bool {
    match (s) {
        case "C" | "CallingConv" | "ForeignName" | "Java" | "JavaMirror" | "JavaImpl" | "JavaHasDefault" |
            "ObjC" | "ObjCMirror" | "ObjCImpl" | "ObjCInit" | "ObjCOptional" | "ForeignGetterName" |
            "ForeignSetterName" | "ArkTS" | "RestParam" | "WriteOnly" | "RawValue" | "HasThis" | "JS" | "JSExport" => true
        case _ => false
    }
}

extend ParserCore {
    func foreignBlock(mods: DeclModifiers): Unit {
        if (!options.interop) { error("foreign declarations are disabled") }
        expect(K.FOREIGN)
        members(K.FOREIGN, mods)
    }
}
