import Foundation

/// The cloth a book without cover art is bound in. This is BookMaster's rule, not a lookalike: the
/// twelve colours and the hash are the ones in BookMaster's `src/lib/cloth.ts`, so a book that has
/// no art is one colour in Pageturner and on BookMaster's pages.
///
/// The hash is FNV-1a over the UTF-16 code units of "title|author" — the web reads `charCodeAt`, not
/// bytes, so a title with an accent or an emoji lands on the same cloth on both. The indices the
/// checks pin come from that script, run through `ios/Checks/bookmaster/jacket-index.mjs`.
enum BookJacket {
    /// Book cloth, the cloth half of the web's pairs: all dark enough for the jacket's white lettering.
    static let cloth: [Int] = [
        0x2F4858, 0x5B3A29, 0x264653, 0x6D2E46, 0x3D5A40, 0x1D3557,
        0x7A4419, 0x4A4E69, 0x2B2D42, 0x8A5A44, 0x40513B, 0x5E4B8B,
    ]

    /// Which cloth a book gets — the web's `hash(...) % COVER_CLOTH.length`, wrapped to 32 bits as
    /// JavaScript's bitwise arithmetic does.
    static func index(title: String, author: String) -> Int {
        var hash: UInt32 = 0x811C_9DC5
        for unit in "\(title)|\(author)".utf16 {
            hash = (hash ^ UInt32(unit)) &* 0x0100_0193
        }
        return Int(hash % UInt32(cloth.count))
    }

    static func colour(title: String, author: String) -> Int {
        cloth[index(title: title, author: author)]
    }

    /// What a book with art is bound in where its boards' edges show past the fore-edge: BookMaster's default cloth
    /// (`--cloth` unset in its src/styles/app.css). A standing book's spine and back take that file's own fallbacks
    /// (`BookSolidView`).
    static let defaultCloth = 0x3A2E25

    /// The edge of a board, a shade darker than its cloth: the web's `color-mix(in srgb, cloth 70%, #000)`.
    static func boardEdge(_ cloth: Int) -> Int {
        func channel(_ shift: Int) -> Int { Int((Double((cloth >> shift) & 0xFF) * 0.7).rounded()) << shift }
        return channel(16) | channel(8) | channel(0)
    }
}
