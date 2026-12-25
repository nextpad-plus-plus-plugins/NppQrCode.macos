# NppQrCode (macOS)

Create a QR code from the selected text in Nextpad++: select text, click the
toolbar button (or Plugins → NppQrCode → Encode selection to QR code), and a
window shows the code with live options — error-correction level, quiet zone,
module colors, text encoding — plus Copy to Clipboard and Save As… (PNG/JPEG).

This is a **clean-room macOS counterpart** of the Windows
[NppQrCode](https://github.com/rdipardo/nppQrCode) plugin by Vladimir
Korobenkov and Robert Di Pardo (GPL-3). None of the Windows Pascal code or its
bundled DelphiZXingQRCode library is reused: QR encoding comes from macOS'
built-in CoreImage `CIQRCodeGenerator`, and the module matrix is re-rendered
as a crisp nearest-neighbor grid with the chosen colors and quiet zone.

## Features

- Encode the current selection (trailing whitespace trimmed, max 2953 bytes)
- Error correction L / M / Q / H
- Quiet zone width (modules) and save scale (pixels per module)
- Foreground / background colors
- Text encodings: Auto (UTF-8), UTF-8 with BOM, ISO 8859-1, Windows-1251,
  URL-encoded — the same set as the Windows plugin
- Encoded-data tab shows exactly what was encoded (e.g. the percent-encoded
  form in URL mode)
- Copy to clipboard (PNG + TIFF flavors), Save As PNG or JPEG
- Toolbar button with light/dark variants; "Follow dark theme" menu toggle
  (when off, the QR window keeps the light appearance)
- Settings persist to `plugins/Config/NppQrCode.ini` across sessions

## Deliberate divergences from the Windows build (v1.0.0)

- QR generation always uses byte mode (CoreImage); the ZXing numeric/
  alphanumeric mode optimizations are not replicated — codes are valid,
  occasionally one version larger for digit-only payloads.
- Saves PNG/JPEG instead of BMP/EMF/JPG (EMF is Windows-only).
- The separate zoomed preview window and the owner-drawn encoding dropdown
  grouping are not ported; the drawing-mode (rounded corners) option is not
  ported — modules are always square.
- The QR window is non-modal.
- The INI uses the same section/key names, but color values are 0xRRGGBB
  (the Windows build stores Delphi TColor BGR values).

## Build

```sh
cmake -B build -DCMAKE_BUILD_TYPE=Release
cmake --build build -j8
cmake --install build
```

## Offline test harness

`tools/qrtool.mm` builds a CLI that round-trips text through the same engine
the plugin uses (encode → PNG → decode via `CIDetector`) — see `probe/PROBE.md`.

## License

The macOS code is original work, MIT-licensed (see LICENSE). The Windows
plugin that defines the feature set is GPL-3 by Vladimir Korobenkov and
Robert Di Pardo; no code or assets from it are included here.
