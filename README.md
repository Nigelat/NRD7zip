# NRD7zip

NRD7zip is a native macOS desktop archive app built around the upstream 7-Zip command-line engine. The goal is to make common 7-Zip tasks feel at home on a Mac while remaining compatible with archives used by Windows 7-Zip.

## What works in this starter

- Choose files and folders and create `.7z`, `.zip`, or `.tar` archives.
- Open an archive and list its contents.
- Extract an archive to a folder you choose.
- Test an archive for errors.
- The app passes process arguments directly to `7zz`; it does not build shell command strings.

This is an early development build, not yet a full replacement for the Windows File Manager. Password entry, progress/cancel controls, drag-and-drop, Finder integration, polished overwrite handling, app packaging/signing, and cross-version compatibility testing remain to be done.

## Build and run on macOS

You need a Mac with Xcode Command Line Tools installed. If needed, open Terminal and run:

```sh
xcode-select --install
```

Then download the project, build the 7-Zip engine, and start the app:

```sh
git clone https://github.com/Nigelat/NRD7zip.git
cd NRD7zip
./scripts/build-7zip-macos.sh
swift run
```

The first engine build fetches the pinned upstream source into the ignored `Vendor/7zip/` folder. The executable is produced at `build/engine/7zz`. The app looks for it there while developing. For a packaged app, place the executable in the app's Resources folder.

You can verify the engine separately with:

```sh
./build/engine/7zz -h
```

## Safety note

Only extract archives you trust. Extraction may replace files with the same names in the destination folder; choose a new or empty folder when in doubt. Never open an archive from an untrusted source without considering the risks of malicious filenames or very large extracted data.

## Source

The 7-Zip engine is fetched from [ip7z/7zip](https://github.com/ip7z/7zip) at revision `d3296e39e1f1f92c7b41c0c3848e65640428d42d`. Keep the upstream notices with any distributed source or binary and review the project's licensing terms before redistribution.
