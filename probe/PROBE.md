# QrProbe — in-app test package for NppQrCode.macos

The QR engine itself is verified OFFLINE (no app needed):

```sh
clang++ -std=c++17 -fobjc-arc -ObjC++ -O2 -I src -o /tmp/claude-502/qrtool \
    tools/qrtool.mm src/QrEngine.mm \
    -framework Cocoa -framework CoreImage -framework UniformTypeIdentifiers
/tmp/claude-502/qrtool roundtrip "HELLO WORLD"            # expect [PASS]
/tmp/claude-502/qrtool roundtrip "café ☕ 日本語テキスト" H  # expect [PASS]
/tmp/claude-502/qrtool roundtrip "Привет мир" M 3          # expect [PASS] (byte-level)
/tmp/claude-502/qrtool roundtrip "hello world & spaces" M 4 # expect [PASS] (URL mode)
```

All four passed at build time (plus a 2900-byte near-capacity payload).

## In-app probe (run by the orchestrator only)

1. Install `NppQrCode` (cmake --install) AND build+install the probe:
   ```sh
   clang++ -std=c++17 -fobjc-arc -ObjC++ -dynamiclib -O2 \
       -arch arm64 -arch x86_64 \
       -I /Users/leto/development/npp/notepad-plus-plus-macos/src \
       -I /Users/leto/development/npp/notepad-plus-plus-macos/scintilla/include \
       -framework Cocoa \
       -o QrProbe.dylib probe/QrProbe.mm
   # install to plugins/QrProbe/QrProbe.dylib
   ```
   (The probe dylib is prebuilt at `probe/QrProbe.dylib`.)
2. `mkdir -p /tmp/claude-502/cs-probe`, launch the app, wait for
   `/tmp/claude-502/cs-probe/qr-probe-done` (~8 s after READY).
3. Read `/tmp/claude-502/cs-probe/qr-probe.log`.

No driver script is needed — the probe clicks the plugin menu item itself by
walking NSApp.mainMenu (no AX, no osascript).

### Expected PASS list (4)

- `menu item 'Encode selection to QR code' found and invoked`
- `'QR Code' panel is visible`
- `panel holds an NSImageView`
- `preview image is non-empty`

RESULT line: `ALL PASS`.

### After the run

- Quit the app gracefully once to exercise the NPPN_SHUTDOWN ini write, then
  check `plugins/Config/NppQrCode.ini` exists (QR_CODE_SETTINGS +
  QR_FORM_OPTIONS sections).
- The probe opens one untitled tab and closes it with a save-point set — no
  user tabs are touched.
- Remove `plugins/QrProbe/` afterwards; remove `plugins/Config/NppQrCode.ini`
  if a pristine state is wanted.

### Visual checks worth a human eye

- Toolbar button shows the QR glyph (light + dark theme variants).
- "Follow dark theme" toggle: when OFF the QR window stays light in a dark
  app; menu checkmark persists across restarts.
- Copy to Clipboard → paste into Preview.app; Save As PNG/JPEG; scan the
  on-screen code with a phone.
