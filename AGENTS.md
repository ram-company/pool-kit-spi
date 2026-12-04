# PoolKit's undocumented macOS interfaces

This package is `PoolKitSPI`, `ram-company/pool-kit-spi`: the code that reaches interfaces macOS does not document, kept out of PoolKit (`ram-company/pool-kit`) so an app that must not link it never resolves it. Today only the `pool` command-line tool (`ram-company/pool-cli`) depends on it.

## Layout

```text
Sources/PoolPhotosSPI    Implementation of PoolKit's PhotoLibraryInternals: the small copies Photos keeps
                         inside its library package, read as files (PhotoLibraryCopies), where that package
                         and its database are (PhotoLibraryPackage), the app an original was saved from,
                         iCloud's medium and large copies, and the people named in Photos' own database,
                         read with the system SQLite (MacPhotoLibraryInternals)
Sources/PoolVisionSPI    Implementation of PoolKit's FaceEmbedder: the face vector macOS makes for its own
                         Photos app
Sources/PoolProcessSPI   Responsibility: the relaunch that makes a command-line tool its own Photos client
Tests/<Module>Tests      Swift Testing suites for the module of that name: PoolPhotosSPITests, PoolVisionSPITests, PoolProcessSPITests
Package.swift            One product per macOS framework reached; PoolKit from `poolKitVersion` up to the next
                         minor version (or its sources in a folder `ios` beside this package), and SwiftMacros
                         at a pinned commit, since it has no tags
LICENSE.md               The licence: PoolKit's, word for word
THIRD_PARTY_NOTICES.md   Third-party licences; its marked block is generated, never edited by hand
README.md                The front page: what each product does, and that apps must not link it
```

## Rules

- Never in an App Store app. Apple rejects apps that use undocumented interfaces; PoolKit itself never depends on this package, and only a host that may use them (the `pool` tool) does.
- The three products follow PoolKit's layout rule as implementations: each depends on PoolKit interface modules (`PoolPhotosSPI` on `PoolSources` and `PoolPhotoLibraryInternals`, `PoolVisionSPI` on `PoolFaces`) and SwiftMacros only, never on a PoolKit implementation or on each other. `PoolProcessSPI` depends on no Pool module. A host hands what it links to the code that needs it through those interfaces; in `pool` that is the one `HostInternals` value `Pool.swift` builds.
- Every private name, whether a class, selector, key, symbol, file name or path inside Photos' library package, goes through `#Obfuscate` from SwiftMacros and is resolved at run time (`NSClassFromString`, `NSSelectorFromString`, `dlsym`), never as a plain symbol or string. Docs, comments, test names and commit messages describe behaviour and never spell one out.
- Anything unexpected means "not available", never a crash: a missing class, selector or symbol, no answer, or a result in another shape. Asking an object for a key it does not have raises an Objective-C exception, which Swift cannot catch and must not unwind through Swift frames, so every accessor is checked with `responds(to:)` before it is read by key, and a value macOS would reject is never set.
- Photos' files and database are only ever read: the database is opened read-only, and a library copy is used only when it is the photo's current picture at the size asked. The content signature's format belongs to `PoolPhotoLibraryInternals` (`PhotoLibrarySignature`), since the Photos source writes it and the copies read the edit time back.
- The face vector: the request's revision is read, never set (an older one raises an exception); the vector is taken in one shape only, 32-bit floats, exactly 128 of them, in exactly their bytes, not all zero; and whether it is available is decided once per process, by asking for the vector of a made-up face box on a blank picture, so a pass never changes its source midway.
- `PoolProcessSPI` is for command-line hosts only: it relaunches the process with responsibility disclaimed so the Photos grant belongs to the tool, not the app that launched it. An app never links it.
- Targets use PoolKit's strict settings (`strict` in `Package.swift`) and `pool`'s style: no formatter runs here, so match the code around a change. What a host uses is `public`, since `package` access stops at this package's edge.
- Each module's tests live beside it in `Tests/<Module>Tests` and name exactly the modules they import; the made-up Photos database they read is written with the system SQLite, its schema through `#Obfuscate` as in the reader, and no test touches Photos. `swift test` here runs them, and CI (`.github/workflows/ci.yml`) runs them on every pull request and push to `main`.
- Raise `poolKitVersion` in `Package.swift` with each PoolKit tag `pool` moves to: `pool` pins PoolKit exactly, and this package must allow that version. `pool` names this package by commit, so a commit `pool` has released with stays in the history.
- A change to `Package.resolved` also changes `THIRD_PARTY_NOTICES.md`: after `swift package resolve`, `python3 Notices/notices.py <this folder>` in a checkout of `ram-company/pool-kit` writes its marked block again from the resolved packages' licence files, leaving PoolKit itself out. `LICENSE.md` changes only together with PoolKit's. CI fails on a stale notices file and on a licence that differs from PoolKit's.
