// qrtool — offline harness for the NppQrCode engine.
//   qrtool roundtrip <text> [ecc] [enc]   encode → decode (CIDetector) → compare
//   qrtool encode <text> <out.png> [ecc] [scale] [quiet]
//   qrtool decode <in.png>
//   qrtool icons <toolbar.png> <toolbar_dark.png>
#import <Cocoa/Cocoa.h>
#import <CoreImage/CoreImage.h>
#import "QrEngine.h"

static NSString *decodePNG(NSURL *url) {
    CIImage *img = [CIImage imageWithContentsOfURL:url];
    if (!img) return nil;
    CIDetector *det = [CIDetector detectorOfType:CIDetectorTypeQRCode
                                         context:nil
                                         options:@{CIDetectorAccuracy: CIDetectorAccuracyHigh}];
    for (CIFeature *f in [det featuresInImage:img]) {
        if ([f isKindOfClass:[CIQRCodeFeature class]])
            return ((CIQRCodeFeature *)f).messageString;
    }
    return nil;
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc < 2) { fprintf(stderr, "usage: qrtool roundtrip|encode|decode|icons ...\n"); return 2; }
        NSString *mode = @(argv[1]);

        if ([mode isEqualToString:@"roundtrip"] && argc >= 3) {
            NSString *text = @(argv[2]);
            NSString *ecc = argc > 3 ? @(argv[3]) : @"M";
            int enc = argc > 4 ? atoi(argv[4]) : 0;
            NSError *err = nil;
            QrResult *r = QrGenerate(text, (QrTextEncoding)enc, ecc, 4, 8,
                                     NSColor.blackColor, NSColor.whiteColor, &err);
            if (!r) { printf("[FAIL] generate: %s\n", err.localizedDescription.UTF8String); return 1; }
            NSURL *tmp = [NSURL fileURLWithPath:
                [NSTemporaryDirectory() stringByAppendingFormat:@"qrtool-%d.png", getpid()]];
            if (!QrWriteImage(r, tmp, NO, &err)) { printf("[FAIL] write\n"); return 1; }
            NSString *decoded = decodePNG(tmp);
            [[NSFileManager defaultManager] removeItemAtURL:tmp error:nil];
            printf("modules=%d metrics=%s\n", r.modules, r.metrics.UTF8String);
            NSString *expect = r.encodedText;
            if (decoded && [decoded isEqualToString:expect]) {
                printf("[PASS] roundtrip '%s'\n", expect.UTF8String);
                return 0;
            }
            if (decoded && (enc == QrEncWin1251 || enc == QrEncLatin1)) {
                // CIDetector exposes non-UTF-8 byte payloads as Latin-1 text.
                // The QR is correct when those bytes equal our encoding of the
                // original — compare at the byte level.
                NSData *got = [decoded dataUsingEncoding:NSISOLatin1StringEncoding];
                NSData *want = [expect dataUsingEncoding:
                    (enc == QrEncWin1251 ? NSWindowsCP1251StringEncoding
                                         : NSISOLatin1StringEncoding)];
                if (got && want && [got isEqualToData:want]) {
                    printf("[PASS] roundtrip (byte-level, legacy encoding) '%s'\n",
                           expect.UTF8String);
                    return 0;
                }
            }
            printf("[FAIL] roundtrip: expected '%s' got '%s'\n",
                   expect.UTF8String, decoded ? decoded.UTF8String : "(nil)");
            return 1;
        }

        if ([mode isEqualToString:@"encode"] && argc >= 4) {
            NSError *err = nil;
            QrResult *r = QrGenerate(@(argv[2]), QrEncUTF8,
                                     argc > 4 ? @(argv[4]) : @"M",
                                     argc > 6 ? atoi(argv[6]) : 4,
                                     argc > 5 ? atoi(argv[5]) : 8,
                                     NSColor.blackColor, NSColor.whiteColor, &err);
            if (!r) { fprintf(stderr, "generate: %s\n", err.localizedDescription.UTF8String); return 1; }
            if (!QrWriteImage(r, [NSURL fileURLWithPath:@(argv[3])], NO, &err)) return 1;
            printf("modules=%d metrics=%s\n", r.modules, r.metrics.UTF8String);
            return 0;
        }

        if ([mode isEqualToString:@"decode"] && argc >= 3) {
            NSString *s = decodePNG([NSURL fileURLWithPath:@(argv[2])]);
            if (!s) { printf("(no QR found)\n"); return 1; }
            printf("%s\n", s.UTF8String);
            return 0;
        }

        if ([mode isEqualToString:@"icons"] && argc >= 4) {
            // Toolbar glyphs: a real (scannable) QR of "QR", black-on-clear and
            // white-on-clear, 1px modules + 1-module quiet zone.
            NSError *err = nil;
            QrResult *light = QrGenerate(@"QR", QrEncUTF8, @"L", 1, 2,
                                         NSColor.blackColor,
                                         [NSColor colorWithWhite:1 alpha:0], &err);
            QrResult *dark = QrGenerate(@"QR", QrEncUTF8, @"L", 1, 2,
                                        [NSColor colorWithWhite:0.92 alpha:1],
                                        [NSColor colorWithWhite:0 alpha:0], &err);
            if (!light || !dark) return 1;
            if (!QrWriteImage(light, [NSURL fileURLWithPath:@(argv[2])], NO, &err)) return 1;
            if (!QrWriteImage(dark, [NSURL fileURLWithPath:@(argv[3])], NO, &err)) return 1;
            printf("icons ok (%d modules)\n", light.modules);
            return 0;
        }

        fprintf(stderr, "bad arguments\n");
        return 2;
    }
}
