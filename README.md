# NRD7zip

NRD7zip is a native macOS desktop archive app built around the upstream 7-Zip command-line engine. The goal is to make common 7-Zip tasks feel at home on a Mac while remaining compatible with archives used by Windows 7-Zip.

## What works in this starter

- Add files and folders and choose every setting in an **Add to Archive** window, like 7-Zip's on Windows: archive name and location, format (7z, zip, tar, wim, gzip, bzip2, xz), compression level, method, dictionary size, word size, solid block size, CPU threads, memory usage, split to volumes, free-form parameters, update mode, path mode, compress shared files, delete files after compression, and password with AES-256 or ZipCrypto (7z can also encrypt file names). Options that do not apply to the chosen format are greyed out. Create builds the archive with a progress bar and Stop; Cancel keeps the files listed so you can choose **Create…** again.
- Right-click archives in Finder to **Open**, **Extract Files…**, **Extract Here**, **Extract to Own Folder** or **Test** them, like 7-Zip's Windows right-click menu. Several archives can be selected at once; with **Extract to Own Folder** each one goes into its own folder, named after the archive, next to it. Right-click any files to **Add to Archive…**, **Add to .7z**, **Add to .zip**, **Compress to .zip and Email**, or **Calculate Checksums**. See "Finder right-click menu" below.
- An **Extract** window like Windows 7-Zip's: destination, path mode (full or no pathnames), overwrite mode (ask, overwrite, skip, rename extracted, rename existing), eliminate duplication of root folder, and an optional password. `.tar.gz`, `.tgz`, `.tar.xz` and similar are unpacked in one step.
- **Tools** menu: checksums (CRC-32, CRC-64, XXH64, MD5, SHA-1, SHA-256, SHA-384, SHA-512, SHA3-256, BLAKE2sp) with a box to paste and compare a checksum, the 7-Zip **Benchmark**, and **Split File…** / **Combine Files…** (name.001, name.002, …).
- **NRD7zip > Settings…** for the default extract options, like Windows 7-Zip's Tools > Options.
- Open archives with **Open With > NRD7zip** or by dropping them on the Dock icon.
- Open an archive and browse its contents in a table, including password-protected 7z and zip archives.
- Enter an archive password in a native macOS sheet. A wrong password asks again; Cancel stops cleanly.
- Extract the selected items, or the whole archive, with the Extract window.
- Test an archive for errors, see its properties (type, method, solid, sizes), and delete selected items from it.
- Stop a running operation with the Stop button (or Command-Period).
- The app passes process arguments directly to `7zz`; it does not build shell command strings. Passwords are sent to `7zz` on standard input, not on the command line, so they do not appear in `ps` or Activity Monitor.

This is an early development build, not yet a full replacement for the Windows File Manager. Drag-and-drop into the archive window, app signing, and cross-version compatibility testing remain to be done.

## Build and run on macOS

You need macOS 13 or later and the Xcode Command Line Tools. If needed, open Terminal and run:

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

For everyday use and testing, build a real app instead of using `swift run`. Typing in password boxes only works reliably in the app bundle, because a program started from Terminal may leave Terminal as the active app:

```sh
./scripts/make-app.sh
open build/apps/Universal/NRD7zip.app
```

`make-app.sh` always builds three apps (all need macOS 13 or later):

| App | For |
| --- | --- |
| `build/apps/AppleSilicon/NRD7zip.app` | Apple Silicon Macs (M1, M2, M3, M4 and later) |
| `build/apps/Intel/NRD7zip.app` | Intel Macs |
| `build/apps/Universal/NRD7zip.app` | any Mac |

### Download a ready-made app

Ready-made apps are on the [Releases page](https://github.com/Nigelat/NRD7zip/releases). Pick `NRD7zip-…-macOS-Universal.zip` if you are unsure; it runs on any Mac with macOS 13 or later. There are also Apple Silicon-only and Intel-only downloads. Every GitHub Actions run also attaches the three apps to the run as downloads.

To publish a new release, push a version tag (for example `git tag v0.3.1 && git push origin v0.3.1`). The Release workflow builds all three apps and attaches them.

### Opening a downloaded app

Downloaded apps are not signed with an Apple Developer ID, so macOS quarantines them and they may bounce in the Dock without opening, even after "Open Anyway". Unzip the app, move it to your Downloads folder, and clear the quarantine before opening it:

```sh
xattr -cr ~/Downloads/NRD7zip.app
open ~/Downloads/NRD7zip.app
```

Apps built on your own Mac with `make-app.sh` do not need this step. If an app still will not start, run `~/Downloads/NRD7zip.app/Contents/MacOS/NRD7zip` in Terminal to see its messages, and check `~/Library/Logs/NRD7zip.log`.

The engine script likewise builds `build/engine/arm64/7zz`, `build/engine/x86_64/7zz` and `build/engine/universal/7zz`. GitHub Actions builds all three apps on every push and attaches them to the run as downloads.

The Activity panel's first line shows the version and build (the git commit) and says "app bundle", so you can confirm which build is running.

The first engine build fetches the pinned upstream source into the ignored `Vendor/7zip/` folder. The executable is produced at `build/engine/7zz`. The app looks for it there while developing (both from `swift run` and from Xcode). You can also point the app at another engine with the `NRD7ZIP_ENGINE` environment variable. For a packaged app, place the executable in the app's Resources folder.

You can verify the engine separately with:

```sh
./build/engine/7zz -h
```

### Using Xcode

Open the package in Xcode with `open Package.swift` (or File > Open and choose the NRD7zip folder), choose the **NRD7zip** scheme and **My Mac**, and press Run. From Terminal, the same build is:

```sh
xcodebuild -scheme NRD7zip -destination 'platform=macOS' build
```

### Automated tests

The tests need full Xcode (not only the Command Line Tools). Build the engine first so the integration tests can run; without it they are skipped.

```sh
./scripts/build-7zip-macos.sh
swift test
```

## Finder right-click menu

NRD7zip adds these items to Finder's right-click menu. They are macOS Services, so they work without an Apple Developer ID. The first five only appear when archives are selected.

| Finder item | Windows 7-Zip item | What it does |
| --- | --- | --- |
| Open Archive with NRD7zip | Open archive | Shows the archive in the NRD7zip window. |
| Extract Files with NRD7zip… | Extract files... | Opens the Extract window. |
| Extract Here with NRD7zip | Extract Here | Extracts next to the archive. |
| Extract to Own Folder with NRD7zip | Extract to "Name\" | Extracts each selected archive into a folder named after it, next to it (`Photos.zip` → `Photos/`). |
| Test Archive with NRD7zip | Test archive | Checks each selected archive for errors. |
| Add to Archive with NRD7zip… | Add to archive... | Opens the Add to Archive window. |
| Add to .7z with NRD7zip | Add to "Name.7z" | Makes `Name.7z` next to the items straight away. |
| Add to .zip with NRD7zip | Add to "Name.zip" | Makes `Name.zip` next to the items straight away. |
| Compress to .zip and Email with NRD7zip | Compress to "Name.zip" and email | Attaches a new zip to a new message in Mail. |
| Calculate Checksums with NRD7zip | CRC SHA | Shows CRC, SHA and other checksums. |

Password-protected archives ask for the password in a sheet. When several archives are extracted, a password that worked for one is tried on the next. Cancelling a password skips that archive; **Stop** stops them all. A split archive is extracted through its first part (`.001` or `.part1.rar`); the other parts are ignored if selected too.

The extract items use the options in **NRD7zip > Settings…**. "Ask before overwrite" (the default) asks once per archive, and only when a file would really be replaced: Replace, Skip, or Keep Both.

To get the items:

1. Put one copy of the app in your Applications folder and open it once, so macOS learns about it.
2. If the items do not appear, refresh the Services list in Terminal with `/System/Library/CoreServices/pbs -flush`, then relaunch Finder (Option-right-click the Finder icon in the Dock > Relaunch).
3. If they still do not appear, or macOS shows them under **Quick Actions** or **Services**, turn them on or off in **System Settings > Keyboard > Keyboard Shortcuts… > Services > Files and Folders**. **NRD7zip > Settings…** has a button that opens that page.

Several copies of the app (for example the three in `build/apps` and one in Downloads) can confuse the Services menu; keep just the one in Applications.

### Windows 7-Zip features: what is in NRD7zip

Added: the right-click items above; the Extract window with path mode, overwrite mode, eliminate duplication of root folder and password; Test; checksums (the CRC SHA menu); Benchmark; Split file and Combine files; archive properties; delete from archive; Settings for the extract defaults.

Not added, and why:

- **Cascaded "7-Zip >" submenu and icons in the menu**: macOS Services cannot have submenus or icons. A Finder Sync extension could, but it must be signed with a paid Apple Developer ID to load.
- **"Extract to "Name\"" with the real name in the menu**: Service titles are fixed, so the item is called "Extract to Own Folder".
- **Add to "Name.7z" and email**: the zip version covers it; most mail recipients cannot open .7z.
- **Two-pane File Manager, Copy/Move, folder history, favourites**: Finder already does this on a Mac.
- **Absolute pathnames when extracting**: it can write anywhere on the disk, so it is left out for safety.
- **Restore file security, alternate data streams, NTFS links**: Windows-only file system features.
- **Self-extracting archives (SFX)**: they are Windows programs and the macOS engine cannot make them.
- **Language page and Editor/Viewer settings**: macOS handles languages, and Finder's Open With handles viewers.

Self-extracting (SFX) archives are shown but greyed out: they are Windows programs, and the macOS 7-Zip engine cannot make them.

## About window

Choose **NRD7zip > About NRD7zip** to see the version, which of the three apps is running (Universal, Apple Silicon or Intel), the build time in Bogota time, and the credits. The large logo comes from `Resources/NRDLogo.png` and the small red NRD wordmark beside OK from `Resources/NRDMark.svg` (shown on macOS 14 and later). `make-app.sh` copies both into each app; to change one, replace the file and keep its name. Without the PNG the window shows the app icon. The About text lives in `AboutInfo` in `Sources/NRD7zipApp/AboutWindow.swift`.

## Manual test: password-protected archives

1. Make test archives. In Terminal, from the NRD7zip folder:

   ```sh
   ENGINE="$PWD/build/engine/7zz"
   mkdir -p /tmp/nrd-test/src/folder && cd /tmp/nrd-test/src
   echo hello > a.txt; echo world > folder/b.txt
   "$ENGINE" a -psecret ../contents-encrypted.7z .
   "$ENGINE" a -psecret -mhe=on ../names-encrypted.7z .
   cd -
   ```

2. Build and start the app with `./scripts/make-app.sh` and then `open build/apps/Universal/NRD7zip.app`. Choose **Open Archive…** > `names-encrypted.7z`. A password sheet appears. Enter `wrong`: the sheet asks again with "Incorrect password". Enter `secret`: the contents appear in the table.
3. Select `folder`, choose **Extract Selected…**, pick an empty folder. Only `folder/b.txt` is extracted and Finder shows the folder.
4. Open `contents-encrypted.7z`. The contents appear without a password (only the data is encrypted) with a lock icon. Choose **Extract All…**: the password sheet appears before extracting.
5. Press **Cancel** in any password sheet, and **Stop** during a long extraction. Each time the status bar returns to **Ready**.
6. With Terminal still open, open an encrypted archive and type the password. The dots must appear in the password field, not in Terminal.

## Safety note

Only extract archives you trust. Extraction may replace files with the same names in the destination folder; choose a new or empty folder when in doubt. Never open an archive from an untrusted source without considering the risks of malicious filenames or very large extracted data.

## Source

The 7-Zip engine is fetched from [ip7z/7zip](https://github.com/ip7z/7zip) at revision `d3296e39e1f1f92c7b41c0c3848e65640428d42d`. Keep the upstream notices with any distributed source or binary and review the project's licensing terms before redistribution.
