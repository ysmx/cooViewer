# cooViewer

🇯🇵 [日本語](README.ja.md) | 🇺🇸 English

cooViewer is an ultra-lightweight image viewer for macOS.

This project builds on [the original cooViewer by coo](https://coo-ona.github.io/cooViewer/), adding Apple Silicon support and improvements to the reading experience.

## Requirements

Universal Binary (Intel x86_64 / Apple Silicon arm64)

- **Intel Mac** — macOS 10.14 Mojave or later (Quick Look extensions require macOS 10.15 Catalina or later)
- **Apple Silicon Mac** — macOS 11 Big Sur or later

## Key improvements

### Redesigned keyboard controls

Default key assignments have been redesigned around `W` / `A` / `S` / `D` and surrounding keys so core viewing actions can be completed with your left hand alone.

| Key | Action |
| --- | --- |
| `←` / `→`, `A` / `D` | Previous / next image, page, or item (`⌥` for start / end, `⇧` to shift spread by 1 page) |
| `↓` / `↑`, `S` / `W` | Next / previous book or folder at the same level (`⌥` for last / first, `⇧` for subfolder start) |
| `E` / `⌘↓` / `Return` | Open Selected Item |
| `Q` / `⌘↑` | Enclosing Folder (`Hold ⌘` to preview position in enclosing folder) |
| `H`–`;` / `Y`–`/` | Open by Position (up to 5 slots in the Folder Browser, up to 5 × 3 in thumbnails) |
| `V` / `R` / `⇧R` | Cycle View Modes / Cycle Reading Mode / Toggle Spread |
| `⇧Q` / `⇧E` | Actual Size on Left / Right in a separate window |
| `B` / `⇧B` / `⌥B` | Next / Previous Bookmark across books and folders / Add/Remove Bookmark |
| `⌥C` / `C` | Place Checkpoint / Switch Back between checkpoint and previous position |
| `?` | “Help → Keyboard Controls” (check assignments by view mode even with no file open) |

You can change keyboard and mouse assignments in “Settings → Input”. When upgrading from 1.7.9, you can adopt the new keyboard shortcuts while keeping your custom assignments.

[Keyboard and mouse controls (Japanese)](docs/keybindings.md) · [Migrating and restoring key assignments (Japanese)](docs/usage.md#割り当ての移行と復元)

### Folder Browser and thumbnails

You can read folders of images in two-page spreads, just like archives and PDFs. Press `R` to change the reading mode and `⇧R` to change which pages appear together.

In **Settings → General → When opening a folder**, choose **Start at First Image** (the default) or **Show Folder Browser**.

The Folder Browser shows one item per slot in a horizontal row. Press `Return` to open the center item. Opening a specific image starts there. With Loop set to continue to another book, you can keep reading across volumes with the arrow keys.

While viewing an image, press `T` to see the images, archives, PDFs, and subfolders in the same folder. The grid selects the slot containing the current image. Each subfolder gets one preview with up to six images. In the Folder Browser, `T` keeps the center item selected. Inside an archive or PDF, `T` shows its pages.

Use `↓` / `↑` to look through neighboring books and folders, and `Q` to go up a level. Press `Esc` or `T` to return to your original view after browsing. If you paged past the edge of the grid into another volume with `←` / `→`, you’ll return to that volume. **Go → Show Folder Browser** centers the current image in its folder.

Images and their thumbnails share the same sort order, shuffle, and reading direction. The book icon in the toolbar changes the spread layout for the grid only.

Use the grid to find bookmarked items or filter by bookmark. Add and remove bookmarks while viewing images or using the Folder Browser. After returning to the same view, press `⌘Z` to undo your last bookmark change.

Turn on **Settings → Appearance → Show thumbnails on open** to start a new book or folder in the same grid you get with `T`. Opening a specific image still takes you straight to that image.

Set Folder Browser slots (default 3) and thumbnail columns and rows (default 3 × 2) independently in **Settings → Appearance → Layout**.

### Switchback

Move back and forth between two places, such as a character list or map and the page you’re reading. Press `⌥C` (“Place Checkpoint”) on any page or spread, then `C` to jump there and back—even across different books or folders ([user guide (Japanese)](docs/usage.md#スイッチバックで2か所を行き来する)).

### macOS integration

- Improved full-screen and multi-display support on macOS Sequoia and later
- Finder thumbnails and Quick Look previews for archives containing images

### Reading and saved previews

- Set shared reading direction and sort order in “Settings → General → Viewing Defaults”, and override or remember per item in the “Browse” menu
- “Browse → Sort By → Shuffle” or “Sort Order → Shuffle” in the thumbnail toolbar (kept per folder until the window closes)
- “Settings → Advanced → Save previews to disk” to reuse covers and thumbnails across launches
- Menu shortcuts reflect your key assignments, reading direction, and view mode
- “Browse → Slide Interval” to change the slideshow interval, with expanded position and color options for the counter and navigation bar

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
