import Foundation

/// Whether a re-added audiobook is one the library has (`ImportDuplicate`): the audiobook form of the single-file
/// duplicate rule, so a second copy is refused — while another rip, or an edition with a different number of parts, is a
/// book of its own and stays.
func audioDuplicateChecks() {
    section("An audiobook added twice")

    let parts = [12_000_000, 11_500_000, 9_800_000]
    let shelf = ImportDuplicate.Tracks(title: "Maeve Fly", author: "CJ Leede", sizes: parts)
    let same = ImportDuplicate.Tracks(title: "Maeve Fly", author: "CJ Leede", sizes: parts)
    check("the same audiobook again is the one on the shelf", ImportDuplicate.isSame(same, shelf))

    check("a part of another size is another rip, kept as its own book",
          !ImportDuplicate.isSame(
              ImportDuplicate.Tracks(title: "Maeve Fly", author: "CJ Leede",
                                     sizes: [12_000_000, 11_500_000, 9_800_001]),
              shelf))
    check("the same name read by someone else is another book",
          !ImportDuplicate.isSame(
              ImportDuplicate.Tracks(title: "Maeve Fly", author: "Another Writer", sizes: parts),
              shelf))
    check("a part fewer is not the same audiobook",
          !ImportDuplicate.isSame(
              ImportDuplicate.Tracks(title: "Maeve Fly", author: "CJ Leede", sizes: [12_000_000, 11_500_000]),
              shelf))
    check("a one-file edition does not match a many-file one",
          !ImportDuplicate.isSame(
              ImportDuplicate.Tracks(title: "Maeve Fly", author: "CJ Leede", sizes: [33_300_000]),
              shelf))
    check("a shelf book with a part gone from the device is not a match",
          !ImportDuplicate.isSame(
              same,
              ImportDuplicate.Tracks(title: "Maeve Fly", author: "CJ Leede", sizes: [12_000_000, nil, 9_800_000])))
    check("nor is a part that could not be measured coming in",
          !ImportDuplicate.isSame(
              ImportDuplicate.Tracks(title: "Maeve Fly", author: "CJ Leede", sizes: [12_000_000, nil, 9_800_000]),
              shelf))
    check("no parts at all is nobody's duplicate",
          !ImportDuplicate.isSame(
              ImportDuplicate.Tracks(title: "Maeve Fly", author: "CJ Leede", sizes: []),
              ImportDuplicate.Tracks(title: "Maeve Fly", author: "CJ Leede", sizes: [])))

    // a kept book whose parts are gone is relinked, not added again: sizes are what went, so the keys are the rest
    let kept = ImportRelink.Shape(title: "Maeve Fly", author: "CJ Leede", parts: 3, ext: "m4b")
    check("the same audiobook gives a kept book its parts back", ImportRelink.isSame(kept, as: kept))
    check("another part count is another audiobook",
          !ImportRelink.isSame(ImportRelink.Shape(title: "Maeve Fly", author: "CJ Leede", parts: 1, ext: "m4b"),
                               as: kept))
    check("another author is another book",
          !ImportRelink.isSame(ImportRelink.Shape(title: "Maeve Fly", author: "Another Writer", parts: 3, ext: "m4b"),
                               as: kept))
    check("another kind of file is another book",
          !ImportRelink.isSame(ImportRelink.Shape(title: "Maeve Fly", author: "CJ Leede", parts: 3, ext: "mp3"),
                               as: kept))
    check("another title is another book",
          !ImportRelink.isSame(ImportRelink.Shape(title: "Other Book", author: "CJ Leede", parts: 3, ext: "m4b"),
                               as: kept))
    check("a book with no parts is nobody's",
          !ImportRelink.isSame(ImportRelink.Shape(title: "Maeve Fly", author: "CJ Leede", parts: 0, ext: ""),
                               as: ImportRelink.Shape(title: "Maeve Fly", author: "CJ Leede", parts: 0, ext: "")))

    // the single-file case: one part, the same bytes — the rule the ebook import already has
    let one = ImportDuplicate.Tracks(title: "A Book", author: "A Writer", sizes: [4_000_000])
    check("a one-file audiobook matches itself", ImportDuplicate.isSame(one, one))
    check("and a different one-file audiobook does not",
          !ImportDuplicate.isSame(one, ImportDuplicate.Tracks(title: "A Book", author: "A Writer",
                                                             sizes: [4_000_001])))
}
