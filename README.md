# ScanApp

A small macOS app for scanning with any scanner that SANE supports.
It runs SANE's `scanimage` tool under the hood. Tested with a Canon PIXMA
MG2555S over USB, a model Canon no longer ships macOS scan software for.

Features (v0.1): pick scanner, resolution and color mode (read from the
scanner), low-res preview, full scan, save as PDF or JPEG.

## Requirements

- macOS 14 or newer (built for Tahoe 26)
- Xcode or the Xcode Command Line Tools (`xcode-select --install`)
- SANE from Homebrew: `brew install sane-backends`
- The scanner must show up in `scanimage -L` first

## Build and run

```sh
./scripts/build-app.sh
open "build/ScanApp.app"
```

For quick testing without a bundle: `swift run`.

## Multi-page PDF

Turn on **Multi-page PDF** in the sidebar. Every Scan adds a page to the list on
the right; put the next sheet on the glass and press Scan (or Return) again. Drag
pages to reorder, right-click or press Delete to remove one, then **Save PDF**
writes all pages into one file. Settings can change between pages; each page
keeps its own size.

## Known guesses / limits

- Resolutions and color modes come from `scanimage -d <device> -A`. If that fails,
  the app falls back to 75/150/300/600 dpi and Color/Gray/Lineart. Scanners that
  report a dpi range get the common values inside that range.
- Always scans the full glass. No crop/area selection yet.
- No progress bar during the scan, only a spinner.
- Multi-page pages live in temp files and are lost if the app quits before you save.

## License

GPL-3.0. See [LICENSE](LICENSE). You may use, change, share and even sell this app,
but any copy or modified version you distribute must also be GPL-3.0 with its
source code available.
