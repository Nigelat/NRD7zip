# NRD7zip

NRD7zip is a native macOS desktop archive app built around the upstream 7-Zip command-line engine. The goal is to make common 7-Zip tasks feel at home on a Mac while remaining compatible with archives used by Windows 7-Zip.

## What works in this starter

- Add files and folders and choose every setting in an **Add to Archive** window, like 7-Zip's on Windows: archive name and location, format (7z, zip, tar, wim, gzip, bzip2, xz), compression level, method, dictionary size, word size, solid block size, CPU threads, memory usage, split to volumes, free-form parameters, update mode, path mode, compress shared files, delete files after compression, and password with AES-256 or ZipCrypto (7z can also encrypt file names). Options that do not apply to the chosen format are greyed out. Create builds the archive with a progress bar and Stop; Cancel keeps the files listed so you can choose **Create…** again.
- Right-click files or folders in Finder and choose **Services > Add to Archive with NRD7zip…** to open the same window (see "Finder right-click menu" below).
- Open an archive and browse its contents in a table, including password-protected 7z and zip archives.
- Enter an archive password in a native macOS sheet. A wrong password asks again; Cancel stops cleanly.
- Extract the selected items, or the whole archive, to a folder you choose.
- Test an archive for errors.
- Stop a running operation with the Stop button (or Command-Period).
- The app passes process arguments directly to `7zz`; it does not build shell command strings. Passwords are sent to `7zz` on standard input, not on the command line, so they do not appear in `ps` or Activity Monitor.

This is an early development build, not yet a full replacement for the Windows File Manager. Drag-and-drop, polished overwrite handling, app packaging/signing, and cross-version compatibility testing remain to be done.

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

The app adds **Add to Archive with NRD7zip…** to Finder's right-click menu, under **Services** (on some Macs it is under **Quick Actions** or at the bottom of the menu). It works without an Apple Developer ID.

1. Put one copy of the app in your Applications folder and open it once, so macOS learns about it.
2. If the item does not appear, refresh the Services list in Terminal with `/System/Library/CoreServices/pbs -flush`, then relaunch Finder (Option-right-click the Finder icon in the Dock > Relaunch).
3. If it still does not appear, turn it on in **System Settings > Keyboard > Keyboard Shortcuts… > Services > Files and Folders > Add to Archive with NRD7zip…**.

Several copies of the app (for example the three in `build/apps` and one in Downloads) can confuse the Services menu; keep just the one in Applications.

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
