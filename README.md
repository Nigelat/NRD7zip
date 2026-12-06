# NRD7zip

NRD7zip is the start of a native macOS app aiming to make 7-Zip's archive features approachable on Mac, with behavior as close to the Windows version as practical.

**Current status:** the SwiftUI app is a starter shell. Archive operations are not connected yet. This repository now includes a repeatable macOS build script for the upstream 7-Zip command-line engine (`7zz`), which is the first working foundation.

## Get started (on a Mac)

1. Install Xcode from the Mac App Store, or install the command-line tools by opening Terminal and running:

   ```sh
   xcode-select --install
   ```

2. Clone this project and open its folder in Terminal:

   ```sh
   git clone https://github.com/Nigelat/NRD7zip.git
   cd NRD7zip
   ```

3. Build the 7-Zip engine:

   ```sh
   ./scripts/build-7zip-macos.sh
   ```

   The first run downloads the pinned upstream source into the ignored `Vendor/7zip/` folder and builds for the Mac you are using (Apple Silicon or Intel). The resulting command-line program is `build/engine/7zz`.

4. Check that the program starts and shows its help:

   ```sh
   ./build/engine/7zz -h
   ```

   You can also use `make build-engine` for step 3. Run `make clean` to remove generated build output; it does not remove the downloaded source.

## What is and is not included yet

- **Included:** a pinned source revision and build script for the upstream 7-Zip `7zz` command-line engine.
- **Not included yet:** a connected graphical archive manager, Finder actions, app signing/distribution, or a tested compatibility matrix.
- The first build is for the current Mac architecture. Universal Apple Silicon + Intel builds and CI checks are follow-up work.

The `7zz` engine is the right first step because the upstream project already provides a GCC/Clang makefile for its full command-line variant. This script uses that build rather than trying to port the Windows GUI directly. We can then build a native macOS interface around the engine and add familiar workflows: open/browse archives, extract, create, test, password-protect, and choose compression settings.

## Next steps

1. Build and smoke-test `7zz` on a Mac.
2. Connect the app to the engine using a process wrapper that passes arguments safely, reports progress, supports cancellation, and presents errors clearly.
3. Implement safe extraction and overwrite confirmation, then archive browsing and creation.
4. Add drag-and-drop, Finder integration, format/password/compression options, and packaging.
5. Test archives created by NRD7zip against Windows 7-Zip and vice versa.

## Source and notices

The engine source is fetched from [ip7z/7zip](https://github.com/ip7z/7zip) at revision `d3296e39e1f1f92c7b41c0c3848e65640428d42d`. The source checkout is intentionally downloaded locally instead of copied into this repository. Review and include the upstream license/notices as appropriate before distributing source or binaries.
