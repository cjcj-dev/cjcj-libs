package cjsyntax

public enum SyntaxKind {
    | Root | File | PackageHeader | Import | ImportGroup | Alias | Features | Feature
    | Declaration | Modifiers | ClassDecl | StructDecl | InterfaceDecl | EnumDecl | EnumCase
    | ExtendDecl | TypeAlias | Function | MacroDecl | Main | Variable | Property | PropertyMember
    | Constructor | PrimaryConstructor | Finalizer | ForeignBlock | MemberList | Constraints | Bounds
    | Parameters | Parameter | MacroExpandParam | TypeParameters | TypeArguments
    | Type | PrimitiveType | RefType | TupleType | FunctionType | OptionalType | VArrayType | LocalMode
    | Pattern | TuplePattern | ConstructorPattern | TypePattern | ConstantPattern | BindingPattern
    | Statement | Block | IfExpr | WhileExpr | DoWhile | ForExpr | MatchExpr | MatchCase | Guard
    | TryExpr | CatchClause | FinallyClause | HandleClause | Effect | Jump | LetCondition
    | UnsafeBlock | Spawn | Synchronized | Exclave | Lambda | LambdaParameters
    | Literal | Interpolation | Reference | Tuple | Paren | ArrayExpr | Prefix | Postfix
    | Binary | Assignment | RangeExpr | Cast | Call | Member | Subscript | OptionalChain | Argument
    | Arguments | Annotation | AnnotationArguments | MacroCall | MacroNodes | Quote | Splice
    | InlineAsm | GlobalAsm | AsmOperand | AsmOptions | Invalid
}

internal type S = SyntaxKind
