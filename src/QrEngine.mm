// QrEngine.mm — see QrEngine.h.
#import "QrEngine.h"
#import <CoreImage/CoreImage.h>
#include <vector>

const int kQrMaxInputBytes = 2953;

static NSError *qrError(NSString *msg) {
    return [NSError errorWithDomain:@"NppQrCode" code:1
                           userInfo:@{NSLocalizedDescriptionKey: msg}];
}

@implementation QrResult
- (NSImage *)image {
    NSImage *img = [[NSImage alloc] initWithSize:NSMakeSize(self.bitmap.pixelsWide,
                                                            self.bitmap.pixelsHigh)];
    [img addRepresentation:self.bitmap];
    return img;
}
- (NSString *)metrics {
    int total = self.modules + 2 * self.quietZone;
    return [NSString stringWithFormat:@"%dx%d (%dx%d)", total, total,
            self.modules, self.modules];
}
@end

static NSData *inputData(NSString *text, QrTextEncoding enc, NSString **encodedOut,
                         NSError **error) {
    NSData *d = nil;
    NSString *shown = text;
    switch (enc) {
        case QrEncUTF8:
            d = [text dataUsingEncoding:NSUTF8StringEncoding];
            break;
        case QrEncUTF8BOM: {
            NSMutableData *m = [NSMutableData dataWithBytes:"\xEF\xBB\xBF" length:3];
            [m appendData:[text dataUsingEncoding:NSUTF8StringEncoding]];
            d = m;
            break;
        }
        case QrEncLatin1:
            d = [text dataUsingEncoding:NSISOLatin1StringEncoding];
            if (!d && error) *error = qrError(@"The selection cannot be represented in ISO 8859-1.");
            break;
        case QrEncWin1251:
            d = [text dataUsingEncoding:NSWindowsCP1251StringEncoding];
            if (!d && error) *error = qrError(@"The selection cannot be represented in Windows-1251.");
            break;
        case QrEncURL: {
            NSCharacterSet *allowed = [NSCharacterSet URLQueryAllowedCharacterSet];
            shown = [text stringByAddingPercentEncodingWithAllowedCharacters:allowed];
            d = [shown dataUsingEncoding:NSASCIIStringEncoding];
            break;
        }
    }
    if (encodedOut) *encodedOut = shown;
    return d;
}

QrResult *QrGenerate(NSString *text, QrTextEncoding enc, NSString *ecc,
                     int quietZone, int scale, NSColor *fg, NSColor *bg,
                     NSError **error) {
    if (text.length == 0) {
        if (error) *error = qrError(@"Nothing to encode.");
        return nil;
    }
    NSString *shown = text;
    NSData *data = inputData(text, enc, &shown, error);
    if (!data) {
        if (error && !*error) *error = qrError(@"The selection cannot be encoded.");
        return nil;
    }
    if ((int)data.length > kQrMaxInputBytes) {
        if (error) *error = qrError(@"Cannot encode that much text! Try a smaller selection.");
        return nil;
    }
    quietZone = MAX(0, MIN(quietZone, 64));
    scale = MAX(1, MIN(scale, 256));

    CIFilter *f = [CIFilter filterWithName:@"CIQRCodeGenerator"];
    [f setValue:data forKey:@"inputMessage"];
    [f setValue:(ecc ?: @"M") forKey:@"inputCorrectionLevel"];
    CIImage *ci = f.outputImage;
    if (!ci || CGRectIsEmpty(ci.extent)) {
        if (error) *error = qrError(@"Cannot encode that much text! Try a smaller selection.");
        return nil;
    }

    // 1:1 grayscale readback of the module matrix. CIQRCodeGenerator renders
    // one pixel per module (its own extent carries no quiet zone).
    const int side = (int)ci.extent.size.width;
    std::vector<uint8_t> px((size_t)side * side, 255);
    CGColorSpaceRef gray = CGColorSpaceCreateDeviceGray();
    CGContextRef readCtx = CGBitmapContextCreate(px.data(), side, side, 8, side,
                                                 gray, kCGImageAlphaNone);
    CIContext *cictx = [CIContext contextWithOptions:
                        @{kCIContextUseSoftwareRenderer: @YES}];
    CGImageRef cg = [cictx createCGImage:ci fromRect:ci.extent];
    CGContextSetInterpolationQuality(readCtx, kCGInterpolationNone);
    CGContextDrawImage(readCtx, CGRectMake(0, 0, side, side), cg);
    CGImageRelease(cg);
    CGContextRelease(readCtx);
    CGColorSpaceRelease(gray);

    // Render the final bitmap: bg fill + fg rects, nearest-neighbor by
    // construction. Both the readback above and the drawing below use CG's
    // bottom-left origin, so orientation is preserved end to end.
    const int totalModules = side + 2 * quietZone;
    const int dim = totalModules * scale;
    NSBitmapImageRep *rep =
        [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                pixelsWide:dim pixelsHigh:dim
                                             bitsPerSample:8 samplesPerPixel:4
                                                  hasAlpha:YES isPlanar:NO
                                            colorSpaceName:NSCalibratedRGBColorSpace
                                               bytesPerRow:0 bitsPerPixel:0];
    NSGraphicsContext *gc = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:gc];
    NSColor *bgc = [bg colorUsingColorSpace:[NSColorSpace sRGBColorSpace]] ?: NSColor.whiteColor;
    NSColor *fgc = [fg colorUsingColorSpace:[NSColorSpace sRGBColorSpace]] ?: NSColor.blackColor;
    if (bgc.alphaComponent > 0.0) {
        [bgc setFill];
        NSRectFill(NSMakeRect(0, 0, dim, dim));
    }
    [fgc setFill];
    for (int y = 0; y < side; y++) {
        for (int x = 0; x < side; x++) {
            if (px[(size_t)y * side + x] < 128) {
                NSRectFill(NSMakeRect((quietZone + x) * scale,
                                      (quietZone + y) * scale, scale, scale));
            }
        }
    }
    [NSGraphicsContext restoreGraphicsState];

    QrResult *r = [QrResult new];
    r.modules = side;
    r.quietZone = quietZone;
    r.bitmap = rep;
    r.encodedText = shown;
    return r;
}

BOOL QrWriteImage(QrResult *r, NSURL *url, BOOL jpeg, NSError **error) {
    NSBitmapImageFileType t = jpeg ? NSBitmapImageFileTypeJPEG : NSBitmapImageFileTypePNG;
    NSDictionary *props = jpeg ? @{NSImageCompressionFactor: @0.9} : @{};
    NSData *d = [r.bitmap representationUsingType:t properties:props];
    if (!d) {
        if (error) *error = qrError(@"Could not encode the image.");
        return NO;
    }
    return [d writeToURL:url options:NSDataWritingAtomic error:error];
}

void QrCopyToClipboard(QrResult *r) {
    NSPasteboard *pb = NSPasteboard.generalPasteboard;
    [pb clearContents];
    NSData *png = [r.bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    NSData *tiff = r.bitmap.TIFFRepresentation;
    NSPasteboardItem *item = [NSPasteboardItem new];
    if (png) [item setData:png forType:NSPasteboardTypePNG];
    if (tiff) [item setData:tiff forType:NSPasteboardTypeTIFF];
    [pb writeObjects:@[item]];
}
