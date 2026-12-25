// QrPanel.mm — see QrPanel.h.
#import "QrPanel.h"
#import "QrEngine.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

@interface QrPanelController : NSObject <NSWindowDelegate>
@property (nonatomic, strong) NSPanel *panel;
@property (nonatomic, copy) NSString *text;
@property (nonatomic, strong) NSPopUpButton *encodingPopup;
@property (nonatomic, strong) NSPopUpButton *eccPopup;
@property (nonatomic, strong) NSTextField *quietField;
@property (nonatomic, strong) NSStepper *quietStepper;
@property (nonatomic, strong) NSTextField *scaleField;
@property (nonatomic, strong) NSStepper *scaleStepper;
@property (nonatomic, strong) NSColorWell *fgWell;
@property (nonatomic, strong) NSColorWell *bgWell;
@property (nonatomic, strong) NSImageView *preview;
@property (nonatomic, strong) NSTextView *encodedView;
@property (nonatomic, strong) NSTextField *metricsLabel;
@property (nonatomic, strong) QrResult *lastResult;
@property (nonatomic) BOOL followDark;
@end

static QrPanelController *sQr = nil;

static NSColor *colorFromRGB(uint32_t rgb) {
    return [NSColor colorWithSRGBRed:((rgb >> 16) & 0xFF) / 255.0
                               green:((rgb >> 8) & 0xFF) / 255.0
                                blue:(rgb & 0xFF) / 255.0 alpha:1.0];
}
static uint32_t rgbFromColor(NSColor *c) {
    NSColor *s = [c colorUsingColorSpace:[NSColorSpace sRGBColorSpace]];
    if (!s) return 0;
    return ((uint32_t)lround(s.redComponent * 255) << 16) |
           ((uint32_t)lround(s.greenComponent * 255) << 8) |
            (uint32_t)lround(s.blueComponent * 255);
}

@implementation QrPanelController

- (instancetype)init {
    if (!(self = [super init])) return nil;
    _text = @"";
    _followDark = YES;
    [self buildPanel];
    return self;
}

static NSTextField *mkLabel(NSString *s) {
    NSTextField *l = [NSTextField labelWithString:s];
    [l setContentHuggingPriority:751 forOrientation:NSLayoutConstraintOrientationHorizontal];
    return l;
}

- (void)buildPanel {
    self.panel = [[NSPanel alloc]
        initWithContentRect:NSMakeRect(0, 0, 460, 560)
                  styleMask:(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                             NSWindowStyleMaskResizable)
                    backing:NSBackingStoreBuffered defer:NO];
    self.panel.title = @"QR Code";
    self.panel.releasedWhenClosed = NO;
    self.panel.delegate = self;
    NSView *root = self.panel.contentView;

    // Row 1: encoding + ECC
    self.encodingPopup = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    [self.encodingPopup addItemsWithTitles:@[
        @"Auto (UTF-8)", @"UTF-8 with BOM", @"ISO 8859-1", @"Windows-1251",
        @"URL-encoded"]];
    self.eccPopup = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    [self.eccPopup addItemsWithTitles:@[
        @"L (7%)", @"M (15%)", @"Q (25%)", @"H (30%)"]];
    [self.eccPopup selectItemAtIndex:1];
    self.encodingPopup.target = self; self.encodingPopup.action = @selector(controlChanged:);
    self.eccPopup.target = self;      self.eccPopup.action = @selector(controlChanged:);
    NSStackView *row1 = [NSStackView stackViewWithViews:@[
        mkLabel(@"Encoding:"), self.encodingPopup,
        mkLabel(@"Error correction:"), self.eccPopup]];
    row1.spacing = 6;

    // Row 2: quiet zone + save scale
    self.quietField = [NSTextField textFieldWithString:@"4"];
    self.quietField.alignment = NSTextAlignmentRight;
    [self.quietField.widthAnchor constraintEqualToConstant:40].active = YES;
    self.quietStepper = [NSStepper new];
    self.quietStepper.minValue = 0; self.quietStepper.maxValue = 16;
    self.quietStepper.intValue = 4; self.quietStepper.increment = 1;
    self.scaleField = [NSTextField textFieldWithString:@"4"];
    self.scaleField.alignment = NSTextAlignmentRight;
    [self.scaleField.widthAnchor constraintEqualToConstant:40].active = YES;
    self.scaleStepper = [NSStepper new];
    self.scaleStepper.minValue = 1; self.scaleStepper.maxValue = 64;
    self.scaleStepper.intValue = 4; self.scaleStepper.increment = 1;
    self.quietField.target = self;   self.quietField.action = @selector(controlChanged:);
    self.quietStepper.target = self; self.quietStepper.action = @selector(stepperChanged:);
    self.scaleField.target = self;   self.scaleField.action = @selector(controlChanged:);
    self.scaleStepper.target = self; self.scaleStepper.action = @selector(stepperChanged:);
    NSStackView *row2 = [NSStackView stackViewWithViews:@[
        mkLabel(@"Quiet zone:"), self.quietField, self.quietStepper,
        mkLabel(@"Scale (px/module):"), self.scaleField, self.scaleStepper]];
    row2.spacing = 6;

    // Row 3: colors
    self.fgWell = [NSColorWell new];
    self.fgWell.color = NSColor.blackColor;
    self.bgWell = [NSColorWell new];
    self.bgWell.color = NSColor.whiteColor;
    for (NSColorWell *w in @[self.fgWell, self.bgWell]) {
        [w.widthAnchor constraintEqualToConstant:44].active = YES;
        [w.heightAnchor constraintEqualToConstant:22].active = YES;
        w.target = self; w.action = @selector(controlChanged:);
    }
    NSStackView *row3 = [NSStackView stackViewWithViews:@[
        mkLabel(@"Foreground:"), self.fgWell,
        mkLabel(@"Background:"), self.bgWell]];
    row3.spacing = 6;

    // Tabs: preview / encoded data
    self.preview = [NSImageView new];
    self.preview.imageScaling = NSImageScaleProportionallyUpOrDown;
    self.preview.wantsLayer = YES;
    self.preview.layer.magnificationFilter = kCAFilterNearest;

    NSScrollView *scroll = [NSScrollView new];
    self.encodedView = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 400, 200)];
    self.encodedView.editable = NO;
    self.encodedView.font = [NSFont userFixedPitchFontOfSize:12];
    self.encodedView.autoresizingMask = NSViewWidthSizable;
    scroll.documentView = self.encodedView;
    scroll.hasVerticalScroller = YES;

    NSTabView *tabs = [NSTabView new];
    NSTabViewItem *t1 = [NSTabViewItem new];
    t1.label = @"Preview"; t1.view = self.preview;
    NSTabViewItem *t2 = [NSTabViewItem new];
    t2.label = @"Encoded data"; t2.view = scroll;
    [tabs addTabViewItem:t1];
    [tabs addTabViewItem:t2];

    // Bottom: metrics + buttons
    self.metricsLabel = mkLabel(@"");
    NSButton *copyBtn = [NSButton buttonWithTitle:@"Copy to Clipboard"
                                           target:self action:@selector(copyClicked:)];
    NSButton *saveBtn = [NSButton buttonWithTitle:@"Save As…"
                                           target:self action:@selector(saveClicked:)];
    NSStackView *btnRow = [NSStackView stackViewWithViews:@[
        self.metricsLabel, [NSView new], copyBtn, saveBtn]];
    btnRow.spacing = 8;

    NSStackView *col = [NSStackView stackViewWithViews:@[row1, row2, row3, tabs, btnRow]];
    col.orientation = NSUserInterfaceLayoutOrientationVertical;
    col.alignment = NSLayoutAttributeLeading;
    col.spacing = 10;
    col.translatesAutoresizingMaskIntoConstraints = NO;
    [root addSubview:col];
    [NSLayoutConstraint activateConstraints:@[
        [col.leadingAnchor constraintEqualToAnchor:root.leadingAnchor constant:14],
        [col.trailingAnchor constraintEqualToAnchor:root.trailingAnchor constant:-14],
        [col.topAnchor constraintEqualToAnchor:root.topAnchor constant:12],
        [col.bottomAnchor constraintEqualToAnchor:root.bottomAnchor constant:-12],
        [tabs.widthAnchor constraintEqualToAnchor:col.widthAnchor],
        [btnRow.widthAnchor constraintEqualToAnchor:col.widthAnchor],
        [tabs.heightAnchor constraintGreaterThanOrEqualToConstant:300],
    ]];
}

- (int)clampField:(NSTextField *)f stepper:(NSStepper *)s {
    int v = f.intValue;
    v = MAX((int)s.minValue, MIN(v, (int)s.maxValue));
    f.intValue = v;
    s.intValue = v;
    return v;
}

- (void)stepperChanged:(NSStepper *)s {
    if (s == self.quietStepper) self.quietField.intValue = s.intValue;
    if (s == self.scaleStepper) self.scaleField.intValue = s.intValue;
    [self regenerate];
}

- (void)controlChanged:(id)sender {
    [self regenerate];
}

- (void)regenerate {
    int quiet = [self clampField:self.quietField stepper:self.quietStepper];
    int scale = [self clampField:self.scaleField stepper:self.scaleStepper];
    NSString *eccs[] = {@"L", @"M", @"Q", @"H"};
    NSError *err = nil;
    QrResult *r = QrGenerate(self.text,
                             (QrTextEncoding)self.encodingPopup.indexOfSelectedItem,
                             eccs[MAX(0, MIN(3, (int)self.eccPopup.indexOfSelectedItem))],
                             quiet, scale, self.fgWell.color, self.bgWell.color, &err);
    self.lastResult = r;
    if (r) {
        self.preview.image = [r image];
        self.metricsLabel.stringValue = [r metrics];
        self.metricsLabel.textColor = NSColor.labelColor;
        self.encodedView.string = r.encodedText ?: @"";
    } else {
        self.preview.image = nil;
        self.metricsLabel.stringValue = err.localizedDescription ?: @"Cannot encode.";
        self.metricsLabel.textColor = NSColor.systemRedColor;
        self.encodedView.string = @"";
    }
}

- (void)copyClicked:(id)sender {
    if (self.lastResult) QrCopyToClipboard(self.lastResult);
}

- (void)saveClicked:(id)sender {
    if (!self.lastResult) return;
    NSSavePanel *sp = [NSSavePanel savePanel];
    if (@available(macOS 11.0, *)) {
        sp.allowedContentTypes = @[[UTType typeWithFilenameExtension:@"png"],
                                   [UTType typeWithFilenameExtension:@"jpg"]];
    }
    sp.nameFieldStringValue = @"qrcode.png";
    QrResult *r = self.lastResult;
    [sp beginSheetModalForWindow:self.panel completionHandler:^(NSModalResponse resp) {
        if (resp != NSModalResponseOK || !sp.URL) return;
        BOOL jpeg = [sp.URL.pathExtension.lowercaseString hasPrefix:@"jp"];
        NSError *err = nil;
        if (!QrWriteImage(r, sp.URL, jpeg, &err)) {
            NSAlert *a = [NSAlert new];
            a.messageText = @"NppQrCode";
            a.informativeText = err.localizedDescription ?: @"Could not save the image.";
            [a runModal];
        }
    }];
}

- (void)applyAppearance {
    self.panel.appearance = self.followDark ? nil
        : [NSAppearance appearanceNamed:NSAppearanceNameAqua];
}

@end

static QrPanelController *controller(void) {
    if (!sQr) sQr = [[QrPanelController alloc] init];
    return sQr;
}

void QrPanelShow(NSString *text) {
    QrPanelController *c = controller();
    c.text = text ?: @"";
    [c applyAppearance];
    [c regenerate];
    if (!c.panel.visible) [c.panel center];
    [c.panel makeKeyAndOrderFront:nil];
}

void QrPanelApplySettings(const QrPanelSettings *s) {
    QrPanelController *c = controller();
    [c.encodingPopup selectItemAtIndex:MAX(0, MIN(4, s->encoding))];
    [c.eccPopup selectItemAtIndex:MAX(0, MIN(3, s->eccIndex))];
    c.quietField.intValue = c.quietStepper.intValue = MAX(0, MIN(16, s->quietZone));
    c.scaleField.intValue = c.scaleStepper.intValue = MAX(1, MIN(64, s->scale));
    c.fgWell.color = colorFromRGB(s->fgColor);
    c.bgWell.color = colorFromRGB(s->bgColor);
}

void QrPanelReadSettings(QrPanelSettings *out) {
    if (!sQr) return;   // never built — caller keeps the loaded values
    out->encoding = (int)sQr.encodingPopup.indexOfSelectedItem;
    out->eccIndex = (int)sQr.eccPopup.indexOfSelectedItem;
    out->quietZone = sQr.quietStepper.intValue;
    out->scale = sQr.scaleStepper.intValue;
    out->fgColor = rgbFromColor(sQr.fgWell.color);
    out->bgColor = rgbFromColor(sQr.bgWell.color);
}

void QrPanelSetFollowDarkTheme(BOOL follow) {
    QrPanelController *c = controller();
    c.followDark = follow;
    [c applyAppearance];
}

void QrPanelClose(void) {
    if (sQr) [sQr.panel close];
}
