# Contracts with BookMaster

Pageturner's copy of the messages it exchanges with BookMaster. The files are
BookMaster's (`BookMaster/contracts/`); a change is made there first and copied
here byte for byte. With both repos checked out side by side, BookMaster's
tests check the copies match.

| File          | What                                                                                      |
| ------------- | ----------------------------------------------------------------------------------------- |
| `covers.json` | `POST /api/pageturner/cover`, its answer, a shelf row's cover, and the cover rule's cases |

`covers.json` is also the rule itself, as cases: which cover a book wears when
both apps set one (`beats`) and what Pageturner does with its own cover and
BookMaster's (`moves`). `ios/Pageturner/Library/CoverRule.swift` runs every
case in the Linux checks (`ios/Checks/bookmaster/run.sh data`), as BookMaster's
`shared/covers.ts` does in its tests.
