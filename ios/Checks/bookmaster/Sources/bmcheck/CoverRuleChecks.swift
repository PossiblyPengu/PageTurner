import Foundation

/// Which cover a book wears when the phone and BookMaster both have one (`CoverRule`), held to the cases BookMaster's
/// tests hold `shared/covers.ts` to — `contracts/covers.json`, the same file in both repos — and the messages the two
/// send each other about it: the push's body, BookMaster's answer, a shelf row's cover.
@MainActor
func runCoverRuleChecks() {
    section("Covers: the one rule, as BookMaster keeps it")

    let path = harness + "/../../../contracts/covers.json"
    guard let data = FileManager.default.contents(atPath: path),
          let contract = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    else {
        check("contracts/covers.json is there to read", false, path)
        return
    }
    func state(_ any: Any?) -> CoverState {
        let o = any as? [String: Any] ?? [:]
        return CoverState(source: (o["source"] as? String).flatMap(CoverSource.init(rawValue:)),
                          at: (o["at"] as? NSNumber)?.doubleValue, square: (o["square"] as? Bool) ?? false)
    }

    let beats = contract["beats"] as? [[String: Any]] ?? []
    check("the contract has the beats cases", beats.count >= 10, "\(beats.count)")
    for c in beats {
        let want = c["beats"] as? Bool
        let got = CoverRule.beats(state(c["offer"]), state(c["current"]))
        check("beats: \(c["case"] as? String ?? "?")", got == want, "got \(got)")
    }

    let moves = contract["moves"] as? [[String: Any]] ?? []
    check("the contract has the moves cases", moves.count >= 10, "\(moves.count)")
    for c in moves {
        let want = (c["move"] as? String).flatMap(CoverRule.Move.init(rawValue:))
        let got = CoverRule.move(local: state(c["local"]), remote: state(c["remote"]))
        check("move: \(c["case"] as? String ?? "?")", got == want, "got \(got)")
    }
    // after one move the two sides agree, or each keeps its own — the next sync finds nothing to do
    let settled = moves.allSatisfy { c in
        var local = state(c["local"]), remote = state(c["remote"])
        switch CoverRule.move(local: local, remote: remote) {
        case .push: remote = local
        case .pull: local = remote
        case .none: break
        }
        return CoverRule.move(local: local, remote: remote) == .none
    }
    check("a cover moves once and settles", settled)

    section("Covers: reading BookMaster's")

    check("no link is no cover, whatever else the row says",
          CoverRule.remote(url: nil, source: "pick", at: 5, square: true) == .none
            && CoverRule.remote(url: "  ", source: "pick", at: 5, square: nil) == .none)
    check("a row's kind, time and shape are read",
          CoverRule.remote(url: "https://x/y.jpg", source: "pick", at: 5, square: true)
            == CoverState(source: .pick, at: 5, square: true))
    check("a row from before the rule: BookMaster's own stored jacket counts as a file's",
          CoverRule.remote(url: "https://bookmaster.pages.dev/api/covers/b1?v=3", source: nil, at: nil, square: nil)
            == CoverState(source: .file, at: 0, square: false)
            && CoverRule.remote(url: "/api/covers/b1", source: nil, at: nil, square: nil).source == .file)
    check("…and any other link as a lookup's",
          CoverRule.remote(url: "https://covers.openlibrary.org/b/id/1-L.jpg", source: nil, at: nil, square: nil)
            == CoverState(source: .found, at: 0, square: false))
    check("an unknown kind is read as if there were none",
          CoverRule.remote(url: "https://x/y.jpg", source: "stolen", at: 9, square: nil).source == .found)
    check("square: album art", CoverRule.isSquare(width: 600, height: 600) && CoverRule.isSquare(width: 1000, height: 950))
    check("not square: a jacket", !CoverRule.isSquare(width: 400, height: 600) && !CoverRule.isSquare(width: 0, height: 0))

    // the shelf row, as BookMaster sends it
    if let row = contract["row"] as? [String: Any] {
        var json = row
        json["userBookId"] = "ub1"; json["bookId"] = "b1"; json["title"] = "Dune"; json["status"] = "reading"
        let decoded = (try? JSONSerialization.data(withJSONObject: json))
            .flatMap { try? JSONDecoder().decode(BMShelfRow.self, from: $0) }
        check("a shelf row's cover decodes", decoded?.coverState == CoverState(source: .file, at: 1790000030000, square: false),
              "\(String(describing: decoded?.coverState))")
        check("…its link leads the jacket guesses", decoded?.coverURLs.first?.absoluteString == row["coverUrl"] as? String)
    } else {
        check("the contract has a shelf row", false)
    }
    // a row cached by a build from before the rule still reads
    let old = #"{"userBookId":"u","bookId":"b","title":"T","status":"read","coverUrl":"https://covers.openlibrary.org/b/id/1-L.jpg"}"#
    let oldRow = try? JSONDecoder().decode(BMShelfRow.self, from: Data(old.utf8))
    check("a cached row from before the rule reads as a lookup's cover", oldRow?.coverState.source == .found)

    // the push, field for field
    if let push = contract["push"] as? [String: Any] {
        let ref = BMBookRef(title: push["title"] as? String ?? "", author: push["author"] as? String ?? "",
                            isbn: push["isbn"] as? String, openLibraryId: nil, userBookId: push["user_book_id"] as? String)
        let sent = BMCoverPush(username: push["username"] as? String ?? "", book: ref,
                               coverB64: push["cover_b64"] as? String ?? "", coverMime: "image/jpeg",
                               state: CoverState(source: .file, at: 1790000030000, square: false))
        let body = (try? JSONEncoder().encode(sent))
            .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        let same = push.allSatisfy { key, value in
            // both sides came through JSONSerialization, so the same value prints the same
            guard let mine = body[key] else { return false }
            return String(describing: mine) == String(describing: value)
        }
        check("the cover push is the contract's, field for field", same && Set(body.keys) == Set(push.keys),
              "\(body.keys.sorted()) vs \(push.keys.sorted())")
        let pick = BMCoverPush(username: "u", book: ref, coverB64: "x", coverMime: "image/jpeg",
                               state: CoverState(source: .pick, at: 1790000031234.4, square: true))
        let pickBody = (try? JSONEncoder().encode(pick))
            .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        check("a pick goes up as one, at a whole ms, with its shape",
              pickBody["cover_source"] as? String == "pick" && (pickBody["cover_at"] as? NSNumber)?.int64Value == 1790000031234
                && pickBody["cover_square"] as? Bool == true, "\(pickBody)")
    } else {
        check("the contract has a push", false)
    }

    // BookMaster's answer
    if let reply = contract["reply"] {
        let decoded = (try? JSONSerialization.data(withJSONObject: reply))
            .flatMap { try? JSONDecoder().decode(BMCoverReply.self, from: $0) }
        check("BookMaster's answer decodes", decoded?.applied == true && decoded?.cover?.source == "file"
                && decoded?.cover?.at == 1790000030000 && decoded?.cover?.square == false
                && decoded?.cover?.url?.hasSuffix("/api/covers/b1?v=1790000030000") == true, "\(String(describing: decoded))")
    }
    let older = try? JSONDecoder().decode(BMCoverReply.self, from: Data(#"{"ok":true}"#.utf8))
    check("…and so does an older BookMaster's bare ok", older?.ok == true && older?.cover == nil)

    section("Covers: a book's own")

    func decodeBook(_ extra: String) -> Book? {
        let json = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","title":"Dune","author":"Frank Herbert","fileName":"d.epub","addedAt":1700000000"#
            + extra + "}"
        return try? JSONDecoder().decode(Book.self, from: Data(json.utf8))
    }
    let legacy = decodeBook("")
    check("a cover from before the rule counts as the file's, at no particular time",
          legacy?.coverState(hasCover: true) == CoverState(source: .file, at: 0, square: false))
    check("no cover file is no cover, whatever the record says",
          decodeBook(#","coverSource":"pick","coverAt":5"#)?.coverState(hasCover: false) == CoverState.none)
    let picked = decodeBook(#","coverSource":"pick","coverAt":1790000030000,"coverSquare":true"#)
    check("a book's cover kind, time and shape are kept",
          picked?.coverState(hasCover: true) == CoverState(source: .pick, at: 1790000030000, square: true))
    check("an unknown kind is dropped, not kept", decodeBook(#","coverSource":"stolen""#)?.coverSource == nil)
    check("a time that is not one is dropped", decodeBook(#","coverSource":"found","coverAt":-4"#)?.coverAt == nil)
    let roundTrip = picked.flatMap { try? JSONEncoder().encode($0) }.flatMap { try? JSONDecoder().decode(Book.self, from: $0) }
    check("…and survive a save", roundTrip?.coverState(hasCover: true) == picked?.coverState(hasCover: true))
    var noted = legacy ?? Book(id: UUID(), title: "", author: "", fileName: "", addedAt: Date())
    noted.noteCover(.found, at: 7, square: false)
    check("noting a cover records it", noted.coverState(hasCover: true) == CoverState(source: .found, at: 7, square: false))
    noted.noteCover(nil, square: true)
    check("a cover taken off forgets its kind",
          noted.coverSource == nil && noted.coverAt == nil && noted.coverSquare == nil)

    section("Covers: what a sync does")

    func book(_ title: String, pin: String? = nil) -> Book {
        var b = Book(id: UUID(), title: title, author: "Frank Herbert", fileName: "x.epub", addedAt: Date())
        b.bookmasterId = pin
        return b
    }
    func row(_ pin: String, _ title: String, cover: String? = nil, source: String? = nil, at: Double? = nil,
             isbn: String? = nil) -> BMShelfRow {
        var r = BMShelfRow(userBookId: pin, bookId: pin, title: title, author: "Frank Herbert", status: "reading")
        r.coverUrl = cover
        r.coverSource = source
        r.coverAt = at
        r.isbn = isbn
        return r
    }
    let ol = "https://covers.openlibrary.org/b/id/1-L.jpg"
    let dune = book("Dune", pin: "r1"), messiah = book("Dune Messiah", pin: "r2")
    let children = book("Children of Dune", pin: "r3"), heretics = book("Heretics of Dune")
    let rows = [
        row("r1", "Dune", cover: ol, source: "found", at: 5),
        row("r2", "Dune Messiah", cover: ol, source: "pick", at: 9),
        row("r3", "Children of Dune", isbn: "9780441104024"),
    ]
    let local: [UUID: CoverState] = [
        dune.id: CoverState(source: .file, at: 0, square: false),
        messiah.id: CoverState(source: .file, at: 0, square: false),
        children.id: .none,
        heretics.id: CoverState(source: .file, at: 0, square: false),
    ]
    let steps = BMCoverPlan.steps(books: [dune, messiah, children, heretics], rows: rows,
                                  local: { local[$0.id] ?? .none }, sent: [:])
    func step(_ b: Book) -> BMCoverStep? { steps.first { $0.book == b.id } }
    check("the book's own art goes up over BookMaster's lookup", step(dune)?.kind == .push && step(dune)?.pin == "r1")
    check("a pick made in BookMaster comes down", step(messiah)?.kind == .pull && step(messiah)?.urls.first?.absoluteString == ol)
    check("a book neither side has a cover for tries the guesses",
          step(children)?.kind == .guess && step(children)?.urls.first?.absoluteString.contains("9780441104024") == true)
    check("a book not on the shelf is left alone", step(heretics) == nil)

    let again = BMCoverPlan.steps(books: [dune], rows: rows, local: { local[$0.id] ?? .none },
                                  sent: [dune.id.uuidString: CoverState(source: .file, at: 0, square: false)])
    check("a cover sent before that BookMaster did not take is not sent again", again.isEmpty)
    let changed = BMCoverPlan.steps(books: [dune], rows: rows,
                                    local: { _ in CoverState(source: .pick, at: 50, square: false) },
                                    sent: [dune.id.uuidString: CoverState(source: .file, at: 0, square: false)])
    check("…until the cover here changes", changed.first?.kind == .push)
    let missed = BMCoverPlan.steps(books: [messiah, children], rows: rows, local: { local[$0.id] ?? .none },
                                   sent: [:], missed: { _ in true })
    check("a download that came to nothing lately is not tried again yet", missed.isEmpty)
}
