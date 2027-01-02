# cjsyntax

`cjsyntax` recognizes Cangjie source without building a compiler AST. The
caller supplies UTF-8 text or structured tokens and owns any syntax tree
built from the result.

```cj
import cjsyntax.*

let source = Source("let xs: Array<Array<Int64>> = []", fileID: 7)
let tokens = lex(source)
let result = parse(tokens, EntryPoint.File)
```

`parseText` combines these operations. `parseTokens` accepts `Array<Token>`
and trusts the supplied kinds, values and origins. `TokenLayout.refreshPos`
computes synthetic spacing and byte positions. If a structured string lacks
interpolation metadata, only that literal is decoded. `TokenStream.token`
includes the metadata when exporting tokens.

## Coordinates

* A row index addresses a lossless token, including trivia and the final
  `END`. `span` is a half-open byte range in the stream's source. `origin`
  identifies the original file and range, even for generated input.
* `LineMap.position` returns a one-based line and Unicode scalar column.
  Pass `byteColumn: true` for a one-based UTF-8 column.
* `ParserOptions.startFrom` and `ParseResult.nextInputOrdinal` count input
  tokens, not rows or parser events. Source whitespace takes no ordinal;
  comments and line breaks do. Explicit structured ordinals are preserved.
  Splitting an operator does not advance its ordinal until the last part
  is consumed. `END` is never counted.

## Consumers

`File` parses through the end of input. Other entry points parse a prefix;
`Fragment` parses an expression prefix. Check `nextInputOrdinal` when the
caller needs to reject extra input. The event stream is in tree order:

* `StartNode` opens `node`; `FinishNode` closes the most recent open node.
* `Token` refers to row `index`. Use `event.span(result.stream)` to get the
  exact slice, including split operators. Interpolation results appear in
  `result.interpolations` in source order; the parent keeps one string token.
* `Missing` identifies the expected `tokenKind` without consuming input.
  `Error` indexes `result.diagnostics`. Builders can decline unsupported
  nodes independently of syntax recovery.

## Tests

The test program is a separate consumer so neither building the package nor
running its checks needs a macro plugin. From the workspace root with a
matching SDK on `PATH`:

```sh
out=$(mktemp -d)
cjpm build -j 4 -m packages/syntaxcore --target-dir "$out"
lib="$out/release/cjsyntax"
cjc -j 4 --import-path "$lib" -L "$lib" -lcjsyntax packages/syntaxcore/tests/main.cj -o "$out/check"
"$out/check"
```
