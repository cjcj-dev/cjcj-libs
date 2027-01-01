package cc

import fs_glob.*
import std.collection.*
import std.fs.*
import std.sync.*

/**
 * Decides whether an object file is still valid.
 *
 * A record next to each object stores the fingerprint of its command and the
 * content hash of every file the compiler read, so touching a file without
 * editing it does not cause a rebuild while editing a header does.
 */
class ObjectCache {
    private let hashes = HashMap<String, UInt64>()
    private let lock = Mutex()

    /** Files the object depends on, or `None` when it has to be compiled. */
    func lookup(object: Path, fingerprint: UInt64): ?Array<String> {
        let record = recordPath(object)
        if (!exists(object) || !exists(record)) {
            return None
        }
        let lines = try {
            String.fromUtf8(File.readFrom(record)).split("\n", removeEmpty: true)
        } catch (_: Exception) {
            return None
        }
        if (lines.isEmpty() || lines[0] != header(fingerprint)) {
            return None
        }
        let inputs = ArrayList<String>()
        for (line in lines[1..]) {
            let space = line.indexOf(" ") ?? return None
            let path = line[space + 1..]
            match (contentHash(path)) {
                case Some(h) where h.toString() == line[0..space] => inputs.add(path)
                case _ => return None
            }
        }
        inputs.toArray()
    }

    func store(object: Path, fingerprint: UInt64, inputs: Array<String>): Unit {
        let text = StringBuilder()
        text.append(header(fingerprint))
        for (path in inputs) {
            // An input that vanished or has a multi-line name cannot be tracked: leave no record.
            if (path.contains("\n")) {
                return
            }
            match (contentHash(path)) {
                case Some(h) => text.append("\n${h} ${path}")
                case None => return
            }
        }
        atomicWrite(recordPath(object), text.toString())
    }

    /** Must run before compiling, so that an interrupted build leaves nothing stale. */
    func invalidate(object: Path): Unit {
        removeIfExists(recordPath(object))
    }

    /** Identifies the object by the command and inputs that produced it. */
    func key(fingerprint: UInt64, inputs: Array<String>): UInt64 {
        var h = Fnv.combine(Fnv.SEED, fingerprint)
        for (path in inputs) {
            h = Fnv.update(h, path)
            h = Fnv.combine(h, contentHash(path) ?? 0)
        }
        h
    }

    private func contentHash(path: String): ?UInt64 {
        synchronized(lock) {
            if (let Some(h) <- hashes.get(path)) {
                return h
            }
        }
        let h = try {
            Fnv.update(Fnv.SEED, File.readFrom(path))
        } catch (_: Exception) {
            return None
        }
        synchronized(lock) {
            hashes[path] = h
        }
        h
    }

    private static func recordPath(object: Path): Path {
        Path(object.toString() + ".inputs")
    }

    private static func header(fingerprint: UInt64): String {
        "cc-object-1 ${fingerprint}"
    }
}

/** 64-bit FNV-1a. */
class Fnv {
    static const SEED: UInt64 = 0xcbf29ce484222325
    private static const PRIME: UInt64 = 0x100000001b3

    @OverflowWrapping
    static func update(seed: UInt64, bytes: Array<Byte>): UInt64 {
        var h = seed
        for (b in bytes) {
            h = (h ^ UInt64(b)) * PRIME
        }
        h
    }

    /** Hashes the text and a terminator, so that adjacent strings cannot run together. */
    static func update(seed: UInt64, text: String): UInt64 {
        combine(update(seed, text.toArray()), 0)
    }

    static func combine(seed: UInt64, value: UInt64): UInt64 {
        update(seed, Array<Byte>(8, {i: Int64 => UInt8((value >> (i * 8)) & 0xff)}))
    }

    static func hex(value: UInt64): String {
        let digits = "0123456789abcdef".toArray()
        String.fromUtf8(Array<Byte>(16, {i: Int64 => digits[Int64((value >> ((15 - i) * 4)) & 0xf)]}))
    }
}

/** Extracts the prerequisites from a Makefile fragment written by `-MMD`. */
func parseDepfile(text: String): Array<String> {
    let bytes = text.toArray()
    let words = ArrayList<String>()
    let word = ArrayList<Byte>()
    var inPrerequisites = false
    func flush(): Unit {
        if (!word.isEmpty()) {
            if (inPrerequisites) {
                words.add(String.fromUtf8(word.toArray()))
            }
            word.clear()
        }
    }
    var i = 0
    while (i < bytes.size) {
        let c = bytes[i]
        let next: Byte = if (i + 1 < bytes.size) {
            bytes[i + 1]
        } else {
            b'\n'
        }
        if (c == b'\\' && (next == b'\n' || next == b'\r')) {
            flush()
            i += 2
            if (next == b'\r' && i < bytes.size && bytes[i] == b'\n') {
                i++
            }
        } else if (c == b'\\' && (next == b' ' || next == b'#')) {
            word.add(next)
            i += 2
        } else if (c == b'$' && next == b'$') {
            word.add(c)
            i += 2
        } else if (c == b':' && !inPrerequisites && (next == b' ' || next == b'\n' || next == b'\r')) {
            word.clear()
            inPrerequisites = true
            i++
        } else if (c == b' ' || c == b'\t' || c == b'\r') {
            flush()
            i++
        } else if (c == b'\n') {
            flush()
            if (inPrerequisites) {
                break // Rules after the first are phony targets.
            }
            i++
        } else {
            word.add(c)
            i++
        }
    }
    flush()
    words.toArray()
}
