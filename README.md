# ScanApp

A small macOS app for scanning with any scanner that
[SANE](http://www.sane-project.org) supports. It runs SANE's `scanimage` tool
under the hood. Tested with a Canon PIXMA MG2555S over USB, a model Canon no
longer ships macOS scan software for.

![ScanApp scanning a multi-page PDF](docs/screenshot.png)

## Features

- Finds connected scanners and reads their resolutions and color modes
- Quick low-resolution preview, then a full scan
- Save as PDF or JPEG, with a quality slider
- Multi-page PDF: scan several sheets one after another, reorder or remove
  pages, then save them as one PDF
- Save only part of a page: draw a selection, move, resize or rotate it, and the
  saved image comes out straight

## Requirements

- macOS 14 or newer (built for Tahoe 26)
- [Homebrew](https://brew.sh)
- Xcode or the Xcode Command Line Tools (`xcode-select --install`)
- A scanner supported by SANE. Check yours in SANE's
  [list of supported devices](http://www.sane-project.org/sane-supported-devices.html).

The build script installs SANE (`sane-backends`) for you from the
[Brewfile](Brewfile).

## Build and run

```sh
git clone https://github.com/felixdanz/ScanApp.git && cd ScanApp
./scripts/build-app.sh
open "build/ScanApp.app"
```

`build-app.sh` checks that Homebrew and the Command Line Tools are present and
stops with a hint if one is missing. It then runs `brew bundle` to install
anything from the Brewfile that is missing, builds the app and ad-hoc signs it
into `build/ScanApp.app`. Drag it to /Applications if you like.

For quick testing without a bundle: `swift run` (needs `brew bundle` once first).

## Scanning

1. Connect and switch on the scanner, then pick it under **Scanner** (press the
   refresh button if it was plugged in after the app started).
2. Choose resolution and color mode.
3. Press **Preview** for a fast low-resolution look, or **Scan** (Return) for the
   real scan.
4. Pick PDF or JPEG under **Save as** and press **Save…** (⌘S).

The quality slider sets the JPEG compression, which is also used for the images
inside a PDF.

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

## Troubleshooting

- **"Could not find the scanimage tool"**: install SANE with
  `brew install sane-backends` (or run `./scripts/build-app.sh` again). The app
  looks for `scanimage` in `/opt/homebrew/bin`, `/usr/local/bin` and
  `/opt/local/bin` (MacPorts).
- **"No scanner found"**: check that the scanner is on and connected, then press
  refresh. In Terminal, `scanimage -L` should list it. If it doesn't, SANE does
  not see the scanner either, so the problem is outside the app.

## Known limits

- Resolutions and color modes come from `scanimage -d <device> -A`. If that fails,
  the app falls back to 75/150/300/600 dpi and Color/Gray/Lineart. Scanners that
  report a dpi range get the common values inside that range.
- No document feeder (ADF) choice: the app always scans from the scanner's
  default source, which is the flatbed on most models.
- Always scans the full glass; the selection is cut out when saving.
- Page thumbnails in multi-page mode show the whole page, not the selected area.
- No progress bar during the scan, only a spinner.
- Multi-page pages live in temp files and are lost if the app quits before you save.

## About this project

This is my first project in Swift. 
I built it using Anthropic's Claude as a coding assistant and reviewer.

## License

GPL-3.0. See [LICENSE](LICENSE). You may use, change, share and even sell this app,
but any copy or modified version you distribute must also be GPL-3.0 with its
source code available.
