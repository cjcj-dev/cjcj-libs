package cc

import fs_glob.*
import std.collection.*
import std.fs.*
import std.sync.*

/**
 * Decides whether an object file is still valid.
 *
 * The depfile lists the inputs. A separate record binds their paths and
 * contents to the command, so a lost or truncated depfile invalidates the hit.
 */
class ObjectCache {
    private let hashes = HashMap<String, UInt64>()
    private let lock = Mutex()

    func matches(object: Path, key: UInt64): Bool {
        let record = recordPath(object)
        if (!exists(object) || !exists(record)) {
            return false
        }
        try {
            File.readFrom(record) == Fnv.hex(key).toArray()
        } catch (_: FSException) {
            false
        }
    }

    func store(object: Path, key: UInt64): Unit {
        atomicWrite(recordPath(object), Fnv.hex(key))
    }

    /** Must run before compiling, so that an interrupted build leaves nothing stale. */
    func invalidate(object: Path): Unit {
        removeIfExists(recordPath(object))
    }

    /** Identifies the object by the command and inputs that produced it. */
    func key(fingerprint: UInt64, inputs: Array<String>): ?UInt64 {
        if (inputs.isEmpty()) {
            return None
        }
        var h = Fnv.combine(Fnv.SEED, fingerprint)
        for (path in inputs) {
            h = Fnv.update(h, path)
            h = Fnv.combine(h, contentHash(path) ?? return None)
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
        } catch (_: FSException | IllegalArgumentException) {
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
}

/** Include both the invocation name and the executable behind any symlinks. */
func toolKey(seed: UInt64, program: Path): UInt64 {
    let info = FileInfo(canonicalize(program))
    var h = Fnv.update(Fnv.update(seed, program.toString()), info.path.toString())
    h = Fnv.combine(h, UInt64(info.size))
    h = Fnv.update(h, info.lastModificationTime.toString())
    // FileInfo timestamps have second precision. Hash small launchers as well,
    // without reading a full compiler binary on every invocation.
    if (info.size <= 65536 && info.canRead()) {
        return Fnv.update(h, File.readFrom(info.path))
    }
    h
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

/** Extracts the prerequisites from a Makefile fragment written by `-MD`. */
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
        } else if (c == b':' && !inPrerequisites && (next == b' ' || next == b'\t' || next == b'\n' || next == b'\r')) {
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
