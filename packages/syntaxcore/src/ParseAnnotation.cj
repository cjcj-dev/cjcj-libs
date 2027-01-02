package cjsyntax

extend ParserCore {
    func hasAnnotation(marker: Int64, word: String): Bool {
        for (i in marker + 1..events.size) {
            if (let S.Annotation <- events[i].node) {
                var row = events[i].index + 1
                while (TokenSpec.trivia(input.kind(row))) { row++ }
                if (input.raw(row) == word) { return true }
            }
        }
        return false
    }

    func builtin(): Bool {
        if (k != K.AT) { return false }
        let word = input.raw(peekIndex(1))
        return match (word) {
            case "CompilerPlugin" | "Attribute" | "Intrinsic" | "OverflowThrowing" | "OverflowWrapping" | "OverflowSaturating" |
                "When" | "FastNative" | "Annotation" | "ConstSafe" | "Deprecated" | "Frozen" | "EnsurePreparedToMock" |
                "NonProduct" | "NoHeapAlloc" | "NoWriteBarrier" | "NoWriteBarrierRec" | "NoStackGrow" |
                "SystemStack" | "RuntimeFn" => true
            case _ => interopAnnotation(word)
        }
    }

    func annotatedLambda(): Bool {
        k == K.AT && peek(2) == K.LCURL && builtin()
    }

    func annotatedDecl(): Bool {
        let state = Checkpoint(this)
        let done = annotations()
        let decl = !done && (k == K.LET || k == K.VAR || k == K.FUNC || k == K.CONST || ModifierRules.modifier(k))
        rollback(state)
        return decl
    }

    // A parenthesized macro invocation supplies the whole declaration.
    func annotations(mods!: DeclModifiers = DeclModifiers()): Bool {
        while (k == K.AT || k == K.AT_EXCL) {
            if (modalAhead()) { break }
            if (builtin()) { annotation(); mods.annotated = true }
            else if (k == K.AT_EXCL) { annotation() }
            else if (macroCall()) { return true }
            else if (expanding) { mods.annotated = true }
            else { mods.macroInput = true }
        }
        return false
    }

    func annotation(): Unit {
        start(S.Annotation)
        if (!eat(K.AT_EXCL)) { expect(K.AT) }
        if (!options.interop && interopAnnotation(text())) { error("interop annotation is disabled") }
        name()
        if (k == K.LSQUARE) { annotationArgs() }
        finish()
    }

    func annotationArgs(): Unit {
        start(S.AnnotationArguments)
        let bracket = eat(K.LSQUARE)
        while (k != K.RSQUARE && k != K.END) {
            argument()
            if (!eat(K.COMMA)) { break }
        }
        if (bracket) { expect(K.RSQUARE) }
        finish()
    }
}
