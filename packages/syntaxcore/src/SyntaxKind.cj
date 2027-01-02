package cjsyntax

public enum SyntaxKind {
    | Root | File | PackageHeader | Import | ImportGroup | Alias | Features | Feature
    | Declaration | Modifiers | ClassDecl | StructDecl | InterfaceDecl | EnumDecl | EnumCase
    | ExtendDecl | TypeAlias | FuncDecl | MacroDecl | MainDecl | VarDecl | PropDecl | PropertyMember
    | Constructor | PrimaryConstructor | Finalizer | ForeignBlock | MemberList | Constraints | Bounds
    | Parameters | Parameter | MacroExpandParam | TypeParameters | TypeArguments
    | Type | PrimitiveType | RefType | TupleType | FunctionType | OptionalType | VArrayType | LocalMode
    | Pattern | TuplePattern | EnumPattern | TypePattern | ConstPattern | WildcardPattern
    | VarPattern | VarOrEnumPattern | ExceptTypePattern | CommandTypePattern
    | Statement | Block | IfExpr | WhileExpr | DoWhile | ForExpr | MatchExpr | MatchCase | Guard
    | TryExpr | CatchClause | FinallyClause | HandleClause | Effect | Jump | LetCondition
    | UnsafeBlock | Spawn | Synchronized | Exclave | Lambda | LambdaParameters
    | Literal | Interpolation | Reference | Tuple | Paren | ArrayExpr | Prefix | Postfix
    | Binary | Assignment | RangeExpr | Cast | Call | Member | Subscript | OptionalChain | Argument
    | Arguments | Annotation | AnnotationArguments | MacroCall | MacroNodes | TokenGroup | Quote | Splice
    | InlineAsm | GlobalAsm | AsmOperand | AsmOptions | Invalid
}

internal type S = SyntaxKind
