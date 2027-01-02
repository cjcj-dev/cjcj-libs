package cjsyntax

public struct Source {
    public let text: String
    public let fileID: UInt64
    public init(text: String, fileID!: UInt64 = 0) {
        this.text = text
        this.fileID = fileID
    }
}
