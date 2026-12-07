// The jacket rule as BookMaster's pages draw it, run here so the checks' pinned indices come from a
// plain JavaScript hash and not from a copy of the Swift: `node ios/Checks/bookmaster/jacket-index.mjs "Dune" "Frank Herbert"`.
// BookMaster's src/lib/cloth.ts holds the same hash; the colours here are Pageturner's own pairs.
const COVER_CLOTH = [
  ["#2f4858", "#e9dcc2"], ["#5b3a29", "#f1e3c8"], ["#264653", "#e9c46a"],
  ["#6d2e46", "#f2d0a9"], ["#3d5a40", "#e8e1c5"], ["#1d3557", "#f1faee"],
  ["#7a4419", "#f6e7cb"], ["#4a4e69", "#f2e9e4"], ["#2b2d42", "#edf2f4"],
  ["#8a5a44", "#f4ede1"], ["#40513b", "#ede4c2"], ["#5e4b8b", "#efe6d8"],
];

/** FNV-1a over the UTF-16 code units, exactly as BookMaster's src/lib/cloth.ts does it. */
const hash = (s) => {
  let h = 0x811c9dc5;
  for (let i = 0; i < s.length; i++) h = Math.imul(h ^ s.charCodeAt(i), 0x01000193);
  return h >>> 0;
};

const [title = "", author = ""] = process.argv.slice(2);
const i = hash(`${title}|${author}`) % COVER_CLOTH.length;
console.log(i, COVER_CLOTH[i][0]);
