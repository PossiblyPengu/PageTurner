import Foundation

/// Whether two files are the same bytes, cheaply enough to ask **before** a copy.
///
/// A re-add used to be caught after the file had been copied into the library and deleted again — hundreds of megabytes
/// of reading and writing for a book that was already there. What has to be known first is only "is this the same file",
/// and a file arrives under whatever name the picker gave it, so the name says nothing: its size and the first and last
/// few kilobytes do. That is the answer a whole-file checksum would give for every case this exists for — a book picked
/// again, once by itself and once inside a folder — at two 64 KB reads a side instead of a pass over the whole book.
enum FileIdentity {
    /// How much of each end is read.
    static let sample = 64 * 1024

    struct Fingerprint: Equatable {
        let size: Int
        let head: Data
        let tail: Data
    }

    /// What a file is, from its size and its two ends — nil when it cannot be read. A file no bigger than one sample has
    /// its whole self in both ends.
    ///
    /// Read through `FileManager`, not `URL.resourceValues`: those are cached on the URL instance, so a file rewritten
    /// at one path (picked again in the picker's folder) kept the size it had at first.
    static func fingerprint(of url: URL) -> Fingerprint? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = (attributes[.size] as? NSNumber)?.intValue else { return nil }
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        let head = (try? handle.read(upToCount: sample)) ?? Data()
        var tail = head
        if size > sample, (try? handle.seek(toOffset: UInt64(size - sample))) != nil {
            tail = (try? handle.read(upToCount: sample)) ?? Data()
        }
        return Fingerprint(size: size, head: head, tail: tail)
    }

    /// Whether two fingerprints are one file: same size, same first bytes, same last bytes.
    static func isSame(_ a: Fingerprint, _ b: Fingerprint) -> Bool {
        a.size == b.size && a.head == b.head && a.tail == b.tail
    }
}
