package cjsyntax

extend ParserCore {
    func modalAhead(): Bool {
        if (k != K.AT) { return false }
        let i = peekIndex(1)
        let j = peekIndex(2)
        if (j != i + 1 || !TokenLayout.modalPair(input.token(i), input.token(j))) { return false }
        let a = input.origin(i)
        let b = input.origin(j)
        return a.fileID == b.fileID && (a.end == b.begin || a.begin == b.begin)
    }

    func localMode(): Bool {
        if (!modalAhead()) { return false }
        start(S.LocalMode)
        if (!options.localMode) { error("local mode is disabled") }
        bump()
        bump()
        if (k == K.NOTEQ) { expect(K.NOT) } else { bump() }
        finish()
        return true
    }
}
