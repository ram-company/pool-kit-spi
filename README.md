# PoolKitSPI

The parts of [PoolKit](https://github.com/ram-company/pool-kit) that use interfaces macOS does not document, as a separate Swift package for macOS 15 and Swift 6.2. The [`pool` command-line tool](https://github.com/ram-company/pool-cli) links it to read a Mac's Photos library faster and more fully than PhotoKit alone allows.

> [!CAUTION]
> Not for production use. These interfaces are undocumented: a macOS update may change or remove any of them, and the code then reports the feature as not available so the host falls back to public API. Apple rejects apps that use undocumented interfaces, so never link this package into an app you submit to the App Store. PoolKit never depends on it and is fit for production on its own.
>
> PoolKit itself sets one undocumented Core ML compile option, on the M6 and A20 Pro only, which may make a model's first load faster; nobody has measured it yet. App Store review may ask about an undocumented option. It is on by default, and `config.fasterNeuralEngineCompile = false` turns it off.

## Install

```swift
.package(url: "https://github.com/ram-company/pool-kit-spi", .upToNextMinor(from: "0.7.0"))
```

You need macOS 15 on Apple silicon and Swift 6.2. The package brings [PoolKit](https://github.com/ram-company/pool-kit) with it, 0.7.0 or a later 0.7 release.

## What's inside

| Library | What it does |
|---|---|
| `PoolPhotosSPI` | What PoolKit's Apple Photos source asks of macOS beyond PhotoKit: the small copies Photos keeps on disk, read as files, the app a photo was saved from, iCloud's smaller copies, and the people named in Photos. Most of it needs Full Disk Access. |
| `PoolVisionSPI` | The face vector macOS makes for its own Photos app, as a PoolKit face embedder. |
| `PoolProcessSPI` | For command-line tools only: relaunches the tool so macOS asks for Photos access in its own name, not the terminal's. |

The products depend on PoolKit's interface modules and on nothing of each other, so a host links only the ones it needs and hands them to PoolKit through its protocols.

## Licence

PoolKitSPI is source-available under the [Pool Source-Available License 1.0](LICENSE.md), the licence PoolKit ships under, which brings in the [PoolKit Terms of Service](https://pool.day/sdk/terms). [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) lists the licences of the software it uses.
