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

`File` and `MacroNodes` parse through the end of input. Other entry points
parse a prefix. Check `nextInputOrdinal` when the caller needs to reject
extra input.

* `ParserOptions.macroScope` defaults to `MacroScope.TopLevel`. Select the
  enclosing member body or `Block` for scoped declarations and expressions.
  `Expression` accepts expressions only. `Arguments` requires commas.
  `Parameters` and `PrimaryParameters` also accept newlines and semicolons
  until the first comma. Only `let` and `var` members of a primary constructor
  can have access modifiers. Raw invocation input remains in `TokenGroup` nodes.
* `Fragment` accepts sequences separated by newlines, semicolons or commas.
  `FragmentKind.Auto` recognizes declarations, typed bindings, wildcards and
  type syntax, preferring expressions for ambiguous names, calls and tuples.
  Set `ParserOptions.fragmentKind` to `Declaration`, `Expression`, `Type` or
  `Pattern` when the caller knows the grammar. For example, `Some(x)` is a
  call in expression mode and an `EnumPattern` in pattern mode.
* `compileCommon` and `compilePlatform` default to `false`. Enabling either
  admits `common` and `specific` modifiers. The contextual spelling `platform`
  is also accepted for `specific` without reserving it as an identifier.
  A `common` class or struct must then declare a constructor.

The event stream is in tree order:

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

The optional differential test uses the compiler parser and the native stdx
fragment parser. With the same SDK and `lib` as above, provide the stdx source
directory (`src/stdx/syntax`), compiler build directory (`target/release`)
and directory containing `libcjselfhost_support`:

```sh
bash packages/syntaxcore/tests/differential/run.sh "$lib" "$stdx_src" "$compiler_libs" "$shim"
```
