# cooViewer

🇯🇵 [日本語](README.ja.md) | 🇺🇸 English

cooViewer is an ultra-lightweight image viewer for macOS.

This project builds on [the original cooViewer by coo](https://coo-ona.github.io/cooViewer/), adding Apple Silicon support and improvements to the reading experience.

## Requirements

Universal Binary (Intel x86_64 / Apple Silicon arm64)

- **Intel Mac** — macOS 10.14 Mojave or later (Quick Look extensions require macOS 10.15 Catalina or later)
- **Apple Silicon Mac** — macOS 11 Big Sur or later

## Key improvements

### Switchback

Switchback is one of the features added to the original cooViewer. Use it to move between a character list or map and the page you’re reading.

- Press `⌥C` (**Place Checkpoint**) on a page or spread. Press `C` (**Switch Back to Checkpoint**) to return to it, even from another folder, archive, or PDF
- At the checkpoint, press `C` again (**Switch Back to Previous Position**) to resume reading. You can have one checkpoint at a time. Closing the window or quitting the app clears it
- Spreads shifted by one page or paired with `⇧R` come back exactly as they were

See the [user guide (Japanese)](docs/usage.md#スイッチバックで2か所を行き来する) for details.

### Arrow keys and WASD

By default, `W`, `A`, `S`, and `D` work like `↑`, `←`, `↓`, and `→`, including with Shift or Option. Press `V` to cycle display modes.

Use `B` and `⇧B` to cycle forward and backward through bookmarks across books and folders. With no windows open, press `B` to open the first bookmark or `⇧B` to open the last. Press `⌥B` to add or remove a bookmark.

Folders show their immediate contents on a shelf. Open an image to browse individual images one at a time. Archives and PDFs support two-page spreads.

In **Settings → Appearance → Layout**, choose the number of slots in the folder view (default 3) and the thumbnail grid for `T` (default 3 columns × 2 rows) independently.

- `←` / `→` move between images, pages, or items, and `⌥←` / `⌥→` jump to the start or end, depending on the reading direction
- `↓` / `↑` move to the next or previous folder, archive, or PDF at the same level, and `⌥↓` / `⌥↑` jump to the last or first one
- `E`, `⌘↓`, or `Return` opens the center item on the shelf. `Q` or `⌘↑` goes back up one level
- When images from subfolders are shown together, `⇧↓` / `⇧↑` jump to the start of the next or current subfolder. Press `⇧↑` at the start to go back one more subfolder

Press `?` or choose **Help → Keyboard Controls** to see the key assignments for each display mode, even with no file open. While reading, the guide shows the keys available in the current view. Customize key assignments in **Settings → Input**.

On first launch after updating, press `Return` to use the new key assignments with your existing customizations. For each conflicting key, your current action stays selected unless you choose the new default. To use all new defaults, clear **Keep existing customizations**. You can restore your previous key assignments in **Settings → Input → Keyboard**. See [Keyboard and mouse controls (Japanese)](docs/keybindings.md).

### macOS integration

- Improved full-screen and multi-display support on macOS Sequoia and later
- Finder thumbnails and Quick Look previews for archives containing images

### Reading and navigation

- Natural sorting of numbers in filenames and support for descending order
- Set the shared reading direction and sort order in **Settings → General → Viewing Defaults**
- Choose **Shuffle** in **Browse → Sort By** or in the thumbnail toolbar. Each folder keeps its shuffled order until you close the viewer window
- Use **Go** to move between images, pages, items, and folders. Use **Bookmarks** to jump to saved positions
- Menu shortcuts reflect your key bindings, reading direction, and zoom level
- Change the slideshow interval in **Browse → Slide Interval** or choose **Default** to use the interval in Settings
- More position and color options for the position counter and navigation bar

### Stability and Japanese filenames

- Improved responsiveness when browsing large collections of folders and archives
- Better handling of damaged archives and unreadable images
- More reliable restoration of history and reading positions for filenames containing Japanese dakuten and handakuten marks

## Installation

### GitHub Releases

Download `cooViewer.zip` from the [latest release](https://github.com/ysmx/cooViewer/releases/latest), extract it, and move `cooViewer.app` to Applications.

### Homebrew

This cask is distributed through a third-party [Homebrew](https://brew.sh/) tap. On first installation, use `brew trust` to trust the cask before installing it.

```bash
brew trust --cask ysmx/cooviewer/cooviewer
brew install --cask ysmx/cooviewer/cooviewer
```

## Supported formats

- **Archives** — ZIP, RAR, CBZ, CBR, 7z, TAR, GZ, BZ2, XZ, LZH/LHA, CAB, and more
- **Images** — JPEG, PNG, GIF, BMP, TIFF, HEIC/HEIF, WebP, AVIF, PSD, and more
- **Camera RAW** — DNG, CR2/CR3, NEF/NRW, ARW/SR2, RAF, RW2, ORF, PEF, and more
- **Other** — PDF, CVBDL, and image folders

Support for some image and RAW formats varies by macOS version.

## Related documentation

- [User guide (Japanese)](docs/usage.md)
- [Keyboard and mouse controls (Japanese)](docs/keybindings.md)
- [Changelog (Japanese)](update-notes.md)
- [Manual for the original version by coo (Japanese)](https://coo-ona.github.io/cooViewer/manual.html)

## Uninstallation

Quit cooViewer and delete `cooViewer.app`. For Homebrew installations, run `brew uninstall --cask cooviewer`.

To remove preferences as well, delete `~/Library/Preferences/jp.coo.cooViewer.plist`.

## Copyright and licenses

cooViewer is distributed under the [MIT License](LICENSE).

See [Third-party notices](Licenses/THIRD_PARTY_NOTICES.md) for XADMaster, UniversalDetector, and Remote Control Wrapper.

The app icon is by vladlucha on [macOS App Icons](https://macosicons.com/?icon=XsWGbR0OuK). macOS generates document icons from the app icon and file extension badges.
