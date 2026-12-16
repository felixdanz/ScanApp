# MG2555S Scan

A small macOS app for scanning with the Canon PIXMA MG2555S over USB.
It runs SANE's `scanimage` tool under the hood.

Features (v0.1): pick scanner, resolution (75 to 600 dpi) and color mode,
low-res preview, full scan, save as PDF or JPEG.

## Requirements

- macOS 14 or newer (built for Tahoe 26)
- Xcode or the Xcode Command Line Tools (`xcode-select --install`)
- SANE from Homebrew: `brew install sane-backends`
- The scanner must show up in `scanimage -L` first

## Build and run

```sh
./scripts/build-app.sh
open "build/MG2555S Scan.app"
```

For quick testing without a bundle: `swift run`.

## Multi-page PDF

Turn on **Multi-page PDF** in the sidebar. Every Scan adds a page to the list on
the right; put the next sheet on the glass and press Scan (or Return) again. Drag
pages to reorder, right-click or press Delete to remove one, then **Save PDF**
writes all pages into one file. Settings can change between pages; each page
keeps its own size.

## Known guesses / limits

- Color mode names (`Color`, `Gray`, `Lineart`) are the SANE pixma names; check
  with `scanimage -d <device> -A` if a mode fails.
- Resolutions are fixed to 75/150/300/600; the device may support others.
- Always scans the full glass. No crop/area selection yet.
- No progress bar during the scan, only a spinner.
- Multi-page pages live in temp files and are lost if the app quits before you save.

## License

GPL-3.0. See [LICENSE](LICENSE). You may use, change, share and even sell this app,
but any copy or modified version you distribute must also be GPL-3.0 with its
source code available.
