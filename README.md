# ScanApp

A small macOS app for scanning with any scanner that SANE supports.
It runs SANE's `scanimage` tool under the hood. Tested with a Canon PIXMA
MG2555S over USB, a model Canon no longer ships macOS scan software for.

Features (v0.1): pick scanner, resolution and color mode (read from the
scanner), low-res preview, full scan, save as PDF or JPEG.

## Requirements

- macOS 14 or newer (built for Tahoe 26)
- [Homebrew](https://brew.sh)
- Xcode or the Xcode Command Line Tools (`xcode-select --install`)

The build script installs SANE (`sane-backends`) for you from the
[Brewfile](Brewfile).

## Build and run

```sh
git clone <this repo> && cd ScanApp
./scripts/build-app.sh
open "build/ScanApp.app"
```

`build-app.sh` checks that Homebrew and the Command Line Tools are present and
stops with a hint if one is missing. It then runs `brew bundle` to install
anything from the Brewfile that is missing, builds the app and ad-hoc signs it
into `build/ScanApp.app`. Drag it to /Applications if you like.

For quick testing without a bundle: `swift run` (needs `brew bundle` once first).

## Multi-page PDF

Turn on **Multi-page PDF** in the sidebar. Every Scan adds a page to the list on
the right; put the next sheet on the glass and press Scan (or Return) again. Drag
pages to reorder, right-click or press Delete to remove one, then **Save PDF**
writes all pages into one file. Settings can change between pages; each page
keeps its own size.

## Saving part of a page

Drag on the scan (or the preview) to draw a selection; only that area is saved.
Drag inside it to move it, drag the dots to resize it, and drag the knob above the
top edge to rotate it. Rotation snaps to straight when close, and Shift gives 15°
steps. The saved image is turned upright and keeps the scan's resolution.
**Whole Page** (or Esc) removes the selection, **Straighten** resets the angle.

A selection drawn on the preview stays in place for the full scan. In multi-page
mode each page keeps its own selection, and a new page starts with the one that
was on screen.

## Known guesses / limits

- Resolutions and color modes come from `scanimage -d <device> -A`. If that fails,
  the app falls back to 75/150/300/600 dpi and Color/Gray/Lineart. Scanners that
  report a dpi range get the common values inside that range.
- Always scans the full glass; the selection is cut out when saving.
- Page thumbnails in multi-page mode show the whole page, not the selected area.
- No progress bar during the scan, only a spinner.
- Multi-page pages live in temp files and are lost if the app quits before you save.

## License

GPL-3.0. See [LICENSE](LICENSE). You may use, change, share and even sell this app,
but any copy or modified version you distribute must also be GPL-3.0 with its
source code available.
