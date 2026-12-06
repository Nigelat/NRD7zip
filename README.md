# NRD7zip

A macOS project to bring 7-Zip archive support to the Mac, starting with a native SwiftUI app and the upstream 7-Zip engine.

> **Status:** starter scaffold. This app shell does not yet create or extract archives; the 7-Zip engine has not been integrated.

## Build and run

Requires macOS 13 or later and the Swift 5.9+ toolchain.

```sh
swift build
swift run
```

The starter window can select files. Archive operations will be added when the engine integration is in place.

## Direction

1. Build and verify the upstream 7-Zip command-line engine for macOS (Apple Silicon first; Intel support can follow).
2. Add a small Swift process wrapper for listing, creating, and extracting archives, with safe argument handling and useful error reporting.
3. Connect the engine to this app, including progress and cancellation.
4. Add archive format/password options, drag-and-drop, and Finder integration.
5. Package and sign the macOS app for distribution.

The upstream source is maintained at [ip7z/7zip](https://github.com/ip7z/7zip). Keep upstream changes isolated where practical so updates can be incorporated cleanly. Check its current license and notices before redistributing binaries or source.

## Development notes

- Keep the interface native to macOS and make archive operations explicit before overwriting or extracting files.
- Treat archive paths and extracted filenames as untrusted input; prevent extraction outside the chosen destination.
- Do not claim compatibility with a format until it has been tested against the integrated engine.
