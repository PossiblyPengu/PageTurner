import Foundation

/// The sittings file (`ReadingLogFile`): a record at a time, so one bad sitting does not empty the log; the file kept as it
/// was when anything could not be read; and dates as seconds since 1970, not `JSONDecoder`'s 2001 default.
func readingLogFileChecks() {
    section("The sittings file")

    let end = Date(timeIntervalSince1970: 1_780_000_000)
    let dune = ReadingSession(bookID: UUID(), title: "Dune", end: end, minutes: 42,
                              progressStart: 0.1, progressEnd: 0.2, audio: false)
    let piranesi = ReadingSession(bookID: UUID(), title: "Piranesi", end: end.addingTimeInterval(3_600), minutes: 7,
                                  progressStart: 0.2, progressEnd: 0.3, audio: true)
    guard let written = ReadingLogFile.encode([dune, piranesi]), let read = ReadingLogFile.read(written) else {
        check("sittings are written and read back", false, "the file did not read at all")
        return
    }
    check("sittings are written and read back", read.sessions == [dune, piranesi] && read.skipped == 0)
    check("a sitting's end is seconds since 1970, not 2001", read.sessions.first?.end == end,
          "\(String(describing: read.sessions.first?.end))")
    check("whether a sitting was a listen comes back", read.sessions.last?.audio == true)

    // one record that cannot be read — a hand-edited file, a shape from before — beside the two that can
    let body = String(decoding: written, as: UTF8.self).dropFirst().dropLast()
    let bad = #"{"bookID":"6F9619FF-8B86-D011-B42D-00C04FC964FF","title":7,"minutes":"a while"}"#
    let mixed = "[" + bad + "," + body + "]"
    guard let lossy = ReadingLogFile.read(Data(mixed.utf8)) else {
        check("a bad record is left out and the good ones are kept", false, "the whole file was refused")
        return
    }
    check("a bad record is left out and the good ones are kept", lossy.sessions == [dune, piranesi] && lossy.skipped == 1,
          "\(lossy.sessions.count) kept, \(lossy.skipped) skipped")

    check("a file that is not a list of sittings answers nothing",
          ReadingLogFile.read(Data(#"{"sessions":[]}"#.utf8)) == nil)
    check("a file cut off answers nothing", ReadingLogFile.read(written.prefix(written.count / 2)) == nil)
    let empty = ReadingLogFile.read(Data("[]".utf8))
    check("a log with no sittings in it reads as none", empty?.sessions.isEmpty == true && empty?.skipped == 0)

    let fm = FileManager.default
    let dir = fm.temporaryDirectory.appendingPathComponent("log-checks-\(UUID().uuidString)")
    try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: dir) }
    let file = dir.appendingPathComponent(ReadingLogFile.name)
    let kept = ReadingLogFile.keepCopy(of: Data(mixed.utf8), beside: file, at: end)
    check("the file as it was is kept beside it, named by the second",
          kept?.lastPathComponent == "reading-log.corrupt-1780000000.json"
              && kept?.deletingLastPathComponent().path == dir.path,
          kept?.path ?? "nothing kept")
    check("and the copy holds the very bytes it could not read",
          kept.flatMap { try? Data(contentsOf: $0) } == Data(mixed.utf8))
}
