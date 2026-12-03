import Foundation

/// The jacket rule has to agree with the web app's (`docs/js/util.js`), or a book wears one colour in
/// Pageturner and another on BookMaster's pages. The pinned indices below were printed by that file's
/// own hash through `ios/Checks/bookmaster/jacket-index.mjs`, so a change on either side shows up here.
func jacketChecks() {
    section("Jackets")
    check("twelve clothes, all different", Set(BookJacket.cloth).count == 12 && BookJacket.cloth.count == 12)
    check("Dune is violet-black", BookJacket.index(title: "Dune", author: "Frank Herbert") == 11,
          "\(BookJacket.index(title: "Dune", author: "Frank Herbert"))")
    check("Piranesi is plum", BookJacket.index(title: "Piranesi", author: "Susanna Clarke") == 3,
          "\(BookJacket.index(title: "Piranesi", author: "Susanna Clarke"))")
    check("Project Hail Mary is slate", BookJacket.index(title: "Project Hail Mary", author: "Andy Weir") == 0,
          "\(BookJacket.index(title: "Project Hail Mary", author: "Andy Weir"))")
    check("an untitled audiobook still gets a cloth", BookJacket.index(title: "Untitled", author: "") == 0,
          "\(BookJacket.index(title: "Untitled", author: ""))")
    check("nothing at all gets one too", BookJacket.index(title: "", author: "") == 7,
          "\(BookJacket.index(title: "", author: ""))")
    // the web hashes UTF-16 code units, so what a Swift `utf8` hash would read differently must agree
    check("an accent and an emoji land where the web puts them", BookJacket.index(title: "Café ☕", author: "Ana Ñu") == 5,
          "\(BookJacket.index(title: "Café ☕", author: "Ana Ñu"))")
    check("so does a title in Chinese", BookJacket.index(title: "書名", author: "著者") == 2,
          "\(BookJacket.index(title: "書名", author: "著者"))")
    check("a cloth is one of the twelve", (0 ..< 12).contains(BookJacket.index(title: "Middlemarch", author: "George Eliot")))
    check("the same book is the same cloth every time",
          BookJacket.colour(title: "Middlemarch", author: "George Eliot") == BookJacket.colour(title: "Middlemarch", author: "George Eliot"))

    // every one of the twelve is reachable, so a shelf of plain jackets is not a wall of one hue
    var seed: UInt64 = 0x9E37_79B9_7F4A_7C15
    let alphabet = Array("abcdefghijklmnopqrstuvwxyz ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789éüñçø☕書名-:;'")
    var seen = Set<Int>()
    for _ in 0 ..< 5_000 {
        seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        let length = Int(seed >> 33) % 24
        var title = ""
        for _ in 0 ..< length {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            title.append(alphabet[Int(seed >> 33) % alphabet.count])
        }
        seen.insert(BookJacket.index(title: title, author: "A"))
    }
    check("five thousand titles reach all twelve cloths", seen.count == 12, "\(seen.sorted())")
}
