import Foundation

/// Whether a file picked again is the same file (`FileIdentity`): the duplicate guard has to answer **before** the copy,
/// so it looks at the size and the two ends rather than at the whole book.
func fileIdentityChecks() {
    section("The same file, before it is copied")

    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("identity-checks-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }

    func write(_ name: String, _ data: Data) -> URL {
        let url = folder.appendingPathComponent(name)
        try? data.write(to: url)
        return url
    }

    // bigger than one sample, so head and tail are different bytes of the file
    let big = Data((0 ..< FileIdentity.sample * 3).map { UInt8($0 % 251) })
    let picked = write("one.epub", big)
    let again = write("picked-again.epub", big)
    var otherTail = big
    otherTail[otherTail.count - 1] = otherTail[otherTail.count - 1] &+ 1
    let tail = write("tail.epub", otherTail)
    var otherHead = big
    otherHead[0] = otherHead[0] &+ 1
    let head = write("head.epub", otherHead)
    let shorter = write("shorter.epub", Data(big.dropLast()))

    guard let fingerprinted = FileIdentity.fingerprint(of: picked) else {
        check("a file can be read for what it is", false, "no fingerprint of \(picked.lastPathComponent)")
        return
    }
    check("a file can be read for what it is", fingerprinted.size == big.count)

    func same(_ url: URL) -> Bool {
        FileIdentity.fingerprint(of: url).map { FileIdentity.isSame(fingerprinted, $0) } ?? false
    }
    check("the same bytes under another name are the same file", same(again))
    check("a different last byte is another file", !same(tail))
    check("a different first byte is another file", !same(head))
    check("a byte fewer is another file", !same(shorter))
    check("a file that is not there has no fingerprint",
          FileIdentity.fingerprint(of: folder.appendingPathComponent("missing.epub")) == nil)

    // smaller than one sample: the whole file is in both ends
    let small = write("small.epub", Data("a short book".utf8))
    let smallAgain = write("small-again.epub", Data("a short book".utf8))
    let smallOther = write("other.epub", Data("a short book!".utf8))
    check("a small file is compared by all of it",
          FileIdentity.fingerprint(of: small) == FileIdentity.fingerprint(of: smallAgain))
    check("and a small one that differs is not it",
          FileIdentity.fingerprint(of: small) != FileIdentity.fingerprint(of: smallOther))

    // a file rewritten at one URL (the picker's folder, the same name): its size is read again, not the URL's first
    let rewritten = write("rewritten.epub", big)
    let before = FileIdentity.fingerprint(of: rewritten)
    try? Data(repeating: 7, count: FileIdentity.sample * 2).write(to: rewritten)
    let after = FileIdentity.fingerprint(of: rewritten)
    check("a file rewritten at the same path is another file, its size read afresh",
          before != nil && after != nil && before != after && after?.size == FileIdentity.sample * 2,
          "\(before?.size ?? -1) / \(after?.size ?? -1)")
}
