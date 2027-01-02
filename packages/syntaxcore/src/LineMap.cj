package cjsyntax

import std.collection.*

public class LineMap {
    private let starts = ArrayList<Int64>()
    private let text: String

    public init(source: Source) {
        text = source.text
        starts.add(0)
        for (i in 0..text.size) {
            if (text[i] == b'\n' || (text[i] == b'\r' && (i + 1 == text.size || text[i + 1] != b'\n'))) {
                starts.add(i + 1)
            }
        }
    }

    // One-based line and column. Byte columns avoid rescanning long lines.
    public func position(offset: Int64, byteColumn!: Bool = false): (Int64, Int64) {
        var lo = 0
        var hi = starts.size
        while (lo + 1 < hi) {
            let mid = (lo + hi) / 2
            if (starts[mid] <= offset) { lo = mid } else { hi = mid }
        }
        var col = offset - starts[lo] + 1
        if (!byteColumn) {
            for (i in starts[lo]..offset) {
                if ((text[i] & 0xc0) == 0x80) { col-- }
            }
        }
        return (lo + 1, col)
    }
}
