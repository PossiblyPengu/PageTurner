import Foundation

/// The made-up BookMaster link the simulator run uses (`BMFake`, Debug builds only): its shelf, partner and a book's
/// notes, decoded here as the client decodes them — a fixture a real BookMaster would reject fails this instead.
func fakeBookMasterChecks() {
    #if DEBUG
    section("Made-up BookMaster link")

    let shelf = BMFake.shelf
    check("the fake shelf decodes, with the book the seeded library has",
          shelf.count == 10 && shelf.contains { $0.title == "Moby-Dick" && $0.status == "reading" },
          "\(shelf.count) rows")
    check("its up-next ladder is 1, 2, and a finished row has stars",
          shelf.first { $0.upNext == 1 }?.title == "Piranesi" && shelf.first { $0.upNext == 2 }?.title == "The Dispossessed"
              && shelf.first { $0.rating == 4 }?.title == "Emma")
    check("a row carries a position, a format and a shelf set aside",
          shelf.first { $0.percent == 64 }?.format == "paper" && shelf.first { $0.percent == 18 }?.title == "Moby-Dick"
              && shelf.first { $0.status == "abandoned" }?.title == "Walden")

    let together = BMFake.together
    check("the fake partner decodes, reading, with a suggestion waiting and one sent",
          together?.partner?.name == "Sam" && together?.partner?.online == true
              && together?.partner?.reading?.percent == 41 && together?.nudges.count == 1
              && together?.sent.count == 1 && together?.notices.count == 3,
          "\(together?.nudges.count ?? -1) nudges")

    let thread = BMFake.thread
    check("the fake thread decodes: one note read, one sealed ahead, the reader's own",
          thread?.you == "debug" && thread?.comments.count == 3
              && thread?.comments.first { $0.id == "c1" }?.content != nil
              && thread?.comments.first { $0.id == "c2" }?.ahead == true
              && thread?.comments.first { $0.id == "c2" }?.content == nil
              && thread?.comments.first { $0.id == "c3" }?.userId == "debug",
          "\(thread?.comments.count ?? -1) notes")
    #endif
}
