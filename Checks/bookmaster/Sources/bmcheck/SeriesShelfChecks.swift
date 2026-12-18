import Foundation

private func volume(_ title: String, _ series: String?, _ index: Double?, read: Double? = nil,
                    audio: Bool = false, opened: Date? = nil) -> Book {
    let file = audio ? "\(title).m4b" : "\(title).epub"
    var b = Book(id: UUID(), title: title, author: "", fileName: file, fileNames: [file], addedAt: Date())
    b.series = series
    b.seriesIndex = index
    b.progression = read
    b.lastOpenedAt = opened
    return b
}

/// Series together (`SeriesShelf`): in reading order, counted by volume, and the book that comes next.
func runSeriesShelfChecks() {
    section("Series")
    let dune1 = volume("Dune", "Dune", 1, read: 1, opened: Date(timeIntervalSince1970: 100))
    let dune1Audio = volume("Dune", "Dune", 1, audio: true)
    let dune2 = volume("Dune Messiah", "Dune", 2)
    let dune2Audio = volume("Dune Messiah", "dune", 2, audio: true)
    let dune3 = volume("Children of Dune", "Dune ", 3)
    let wind = volume("The Name of the Wind", "The Kingkiller Chronicle", 1, read: 0.4, opened: Date(timeIntervalSince1970: 500))
    let fear = volume("The Wise Man's Fear", "Kingkiller Chronicle", 2)
    let alone = volume("Kitchen Confidential", nil, nil)
    let groups = SeriesShelf.groups([dune3, alone, fear, dune2Audio, dune1Audio, wind, dune2, dune1])

    check("one group per series, however it is spelled", groups.count == 2, "\(groups.map(\.name))")
    check("the series read most lately first", groups.first?.name == "The Kingkiller Chronicle", groups.first?.name ?? "")
    let dune = groups.first { $0.key == SeriesShelf.key("Dune") }
    check("in reading order, the ebook before its audiobook",
          dune?.books.map(\.id) == [dune1.id, dune1Audio.id, dune2.id, dune2Audio.id, dune3.id],
          dune?.books.map(\.title).joined(separator: ", ") ?? "")
    check("counted by volume, and read when either edition is", dune?.volumes == 3 && dune?.finished == 1,
          "\(dune?.volumes ?? -1) / \(dune?.finished ?? -1)")
    check("next is the volume after the furthest read", dune?.next?.title == "Dune Messiah", dune?.next?.title ?? "nil")
    check("with nothing read, the one under way", groups.first?.next?.id == wind.id)
    check("the name most books use", dune?.name == "Dune", dune?.name ?? "")

    let all = [dune1, dune1Audio, dune2, dune2Audio, dune3, alone]
    check("after an ebook, the next ebook", SeriesShelf.next(after: dune1, in: all)?.id == dune2.id)
    check("after an audiobook, the next audiobook", SeriesShelf.next(after: dune1Audio, in: all)?.id == dune2Audio.id)
    check("a volume already read is passed over",
          SeriesShelf.next(after: dune1, in: [dune1, volume("Dune Messiah", "Dune", 2, read: 1), dune3])?.id == dune3.id)
    check("the last of a series has no next", SeriesShelf.next(after: dune3, in: all) == nil)
    check("a book in no series has no next", SeriesShelf.next(after: alone, in: all) == nil)
    var done = dune3
    done.progression = 1
    check("every volume read, nothing next", SeriesShelf.groups([dune1, volume("Dune Messiah", "Dune", 2, read: 1), done]).first?.next == nil)

    check("where a book sits", SeriesShelf.place(of: dune2) == "Book 2 of Dune"
          && SeriesShelf.place(of: volume("Novella", "Dune", 2.5)) == "Book 2.5 of Dune"
          && SeriesShelf.place(of: volume("Extra", "Dune", nil)) == "Dune"
          && SeriesShelf.place(of: alone) == nil)

    // the wall gathers the series that have more than one volume; a lone volume stays in it
    let solo = volume("Solo", "A Lone Series", 1)
    let shelf = [dune1, dune1Audio, dune2, dune3, wind, fear, alone, solo]
    let split = SeriesShelf.gathered(shelf)
    check("a series of more than one volume is gathered; a lone volume is no group",
          Set(split.series.map(\.key)) == Set([SeriesShelf.key("Dune"), SeriesShelf.key("The Kingkiller Chronicle")])
          && split.series.allSatisfy { $0.volumes > 1 },
          split.series.map(\.name).joined(separator: ", "))
    check("the books left over are the lone volume and the book in no series",
          Set(split.rest.map(\.id)) == Set([alone.id, solo.id]),
          split.rest.map(\.title).joined(separator: ", "))
    check("gathered, the series and the rest hold every book once",
          Set(split.series.flatMap { $0.books.map(\.id) } + split.rest.map(\.id)) == Set(shelf.map(\.id))
          && split.series.flatMap { $0.books.map(\.id) }.count + split.rest.count == shelf.count)
    check("with no series of two volumes, nothing is gathered",
          SeriesShelf.gathered([alone, solo]).series.isEmpty && SeriesShelf.gathered([alone, solo]).rest.count == 2)

    // Queue the Series: the series' audiobooks on the phone, not finished, in reading order
    let dune3Audio = volume("Children of Dune", "Dune", 3, read: 1, audio: true)
    let listened = SeriesShelf.groups([dune1, dune1Audio, dune2, dune2Audio, dune3, dune3Audio])
        .first { $0.key == SeriesShelf.key("Dune") }
    check("a series' audiobooks are its audiobooks on the phone, in reading order",
          listened.map { SeriesShelf.audiobooks($0).map(\.id) } == [dune1Audio.id, dune2Audio.id, dune3Audio.id],
          listened.map { SeriesShelf.audiobooks($0).map(\.title).joined(separator: ", ") } ?? "nil")
    check("…a book in the cloud, with no file here, is not one to queue",
          listened.map { SeriesShelf.audiobooks($0, away: [dune2Audio.id]).map(\.id) }
              == [dune1Audio.id, dune3Audio.id])
    check("what Queue the Series queues leaves out what is finished",
          listened.map { SeriesShelf.queueable($0).map(\.id) } == [dune1Audio.id, dune2Audio.id])
    check("…and a finished audiobook is left out even when its peers are not",
          listened.map { SeriesShelf.queueable($0, away: [dune1Audio.id]).map(\.id) } == [dune2Audio.id])
    check("an ebook in a series is never queued, however unread",
          listened.map { SeriesShelf.queueable($0).allSatisfy(\.isAudio) } == true)
}
