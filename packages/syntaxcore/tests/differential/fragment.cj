package stdx.syntax

// Compile with the stdx parser sources to use the same single-fragment entry
// as its diagnostics tests, before the public wrapper checks rendered length.
public func fragmentKind(code: String): (String, Int64) {
    let (node, diagnostics) = Parser.parseText(code)
    if (let Some(n) <- node) {
        if (n is Lambda) { return ("lambda", diagnostics.size) }
        if (n is FuncDecl) { return ("func", diagnostics.size) }
        if (n is ClassDecl) { return ("class", diagnostics.size) }
    }
    return ("invalid", diagnostics.size)
}
