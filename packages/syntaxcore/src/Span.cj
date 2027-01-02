package cjsyntax

// Half-open UTF-8 byte offsets, independent of the consumer's column units.
public struct Span {
    public let fileID: UInt64
    public let begin: Int64
    public let end: Int64
    public init(fileID: UInt64, begin: Int64, end: Int64) {
        this.fileID = fileID
        this.begin = begin
        this.end = end
    }
}
