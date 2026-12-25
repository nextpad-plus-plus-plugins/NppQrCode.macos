// QrEngine — QR generation via CoreImage CIQRCodeGenerator, rendered as a
// crisp module grid with custom colors and quiet zone. Clean-room; no code
// from the Windows NppQrCode (Delphi) plugin.
#pragma once
#import <Cocoa/Cocoa.h>

typedef NS_ENUM(int, QrTextEncoding) {
    QrEncUTF8 = 0,     // "Auto (UTF-8)"
    QrEncUTF8BOM,      // UTF-8 with BOM prepended
    QrEncLatin1,       // ISO 8859-1
    QrEncWin1251,      // Windows-1251 (Cyrillic)
    QrEncURL,          // percent-encoded ASCII
};

extern const int kQrMaxInputBytes;   // 2953 — QR binary capacity ceiling

@interface QrResult : NSObject
@property (nonatomic) int modules;                       // matrix side, modules
@property (nonatomic) int quietZone;                     // modules of padding
@property (nonatomic, strong) NSBitmapImageRep *bitmap;  // rendered image
@property (nonatomic, copy) NSString *encodedText;       // the text actually encoded
- (NSImage *)image;
- (NSString *)metrics;   // "29x29 (21x21)" — total (data) modules
@end

// Returns nil and fills *error on: unencodable text in the chosen encoding,
// input too large, or generator failure. ecc is one of @"L" @"M" @"Q" @"H".
// scale = pixels per module (>=1). bg may have alpha 0 for transparency.
QrResult *QrGenerate(NSString *text, QrTextEncoding enc, NSString *ecc,
                     int quietZone, int scale, NSColor *fg, NSColor *bg,
                     NSError **error);

BOOL QrWriteImage(QrResult *r, NSURL *url, BOOL jpeg, NSError **error);
void QrCopyToClipboard(QrResult *r);
