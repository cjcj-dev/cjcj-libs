package cc

import build_env.*
import fs_glob.*
import std.collection.*
import std.fs.*

/** Members per `ar` invocation, to stay below command line length limits. */
private const ARCHIVE_CHUNK: Int64 = 100

/** Creates `library` from `objects` unless the recorded `key` shows it is current. */
func writeArchive(archiver: Path, library: Path, objects: Array<Path>, key: UInt64, apple: Bool): Unit {
    let record = Path(library.toString() + ".key")
    let expected = Fnv.hex(Fnv.update(key, archiver.toString()))
    if (exists(library) && exists(record) && File.readFrom(record) == expected.toArray()) {
        return
    }
    removeIfExists(record)
    // Start from scratch: appending to an old archive would keep removed members.
    let temp = Path(library.toString() + ".tmp")
    removeIfExists(temp)
    // Apple's ar has no deterministic mode; ZERO_AR_DATE has the same effect there.
    let append = if (apple) {
        "cq"
    } else {
        "cqD"
    }
    var start = 0
    while (start < objects.size) {
        let end = min(start + ARCHIVE_CHUNK, objects.size)
        let arguments = ArrayList<String>([append, temp.toString()])
        for (object in objects[start..end]) {
            arguments.add(object.toString())
        }
        runArchiver(archiver, arguments.toArray())
        start = end
    }
    runArchiver(archiver, ["s", temp.toString()])
    rename(temp, to: library, overwrite: true)
    atomicWrite(record, expected)
}

private func runArchiver(archiver: Path, arguments: Array<String>): Unit {
    let output = runCommand(archiver.toString(), arguments,
        environment: HashMap<String, String>([("ZERO_AR_DATE", "1")]))
    if (!output.success) {
        throw CcException("archiver failed with exit code ${output.exitCode}: " +
            "${describeCommand(archiver.toString(), arguments)}\n${output.stderr}")
    }
}
