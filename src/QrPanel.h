// QrPanel — the "QR Code" window: options, live preview, encoded-data tab,
// copy / save. One panel per app; each show refreshes the source text.
#pragma once
#import <Cocoa/Cocoa.h>

// Settings round-trip (owned by QrPlugin.mm's INI layer).
typedef struct QrPanelSettings {
    int encoding;        // QrTextEncoding
    int eccIndex;        // 0..3 = L M Q H
    int quietZone;       // modules
    int scale;           // px per module for save/copy
    uint32_t fgColor;    // 0xRRGGBB
    uint32_t bgColor;    // 0xRRGGBB
} QrPanelSettings;

void QrPanelShow(NSString *text);
void QrPanelApplySettings(const QrPanelSettings *s);
void QrPanelReadSettings(QrPanelSettings *out);
void QrPanelSetFollowDarkTheme(BOOL follow);   // NO forces Aqua appearance
void QrPanelClose(void);
