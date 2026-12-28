// QrProbe — in-app probe for NppQrCode.macos. DO NOT run outside a
// supervised test slot. Install alongside NppQrCode, launch, read
// /tmp/claude-502/cs-probe/qr-probe.log, then REMOVE both.
//
// What it verifies in-app (the engine itself is covered offline by qrtool):
//   1. the NppQrCode menu commands exist (FuncItems registered),
//   2. "Encode selection to QR code" on a real selection opens the
//      "QR Code" panel (window present, title match),
//   3. the panel preview holds a non-empty image,
//   4. closing the panel + NPPN_SHUTDOWN writes NppQrCode.ini.
#import <Cocoa/Cocoa.h>
#import <objc/runtime.h>
#include "Scintilla.h"
#include "NppPluginInterfaceMac.h"
#include <cstdio>
#include <cstring>
#include <string>

static NppData g_npp;
static FILE *g_log = nullptr;
static int g_fail = 0;

#define DIR_ "/tmp/claude-502/cs-probe"

static void P(bool ok, const char *what) {
    if (!ok) g_fail++;
    fprintf(g_log, "[%s] %s\n", ok ? "PASS" : "FAIL", what);
    fflush(g_log);
}
static intptr_t npp(uint32_t m, uintptr_t w = 0, intptr_t l = 0) {
    return g_npp._sendMessage(g_npp._nppHandle, m, w, l);
}
static intptr_t sci(uint32_t m, uintptr_t w = 0, intptr_t l = 0) {
    return g_npp._sendMessage(g_npp._scintillaMainHandle, m, w, l);
}

static void runStep(int step);
static void next(int s, double d) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(d * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ runStep(s); });
}

static NSWindow *qrWindow(void) {
    for (NSWindow *w in [NSApp windows])
        if (w.visible && [w.title isEqualToString:@"QR Code"]) return w;
    return nil;
}

static NSImageView *findImageView(NSView *root) {
    NSMutableArray *stack = [NSMutableArray arrayWithObject:root];
    while (stack.count) {
        NSView *v = stack.lastObject;
        [stack removeLastObject];
        if ([v isKindOfClass:[NSImageView class]]) return (NSImageView *)v;
        for (NSView *sub in v.subviews) [stack addObject:sub];
    }
    return nil;
}

// Invoke a plugin FuncItem via the host plugin menu (by walking NSApp's
// main menu: Plugins > NppQrCode > <item>). Avoids AX entirely.
static BOOL clickPluginMenu(NSString *pluginName, NSString *itemTitle) {
    NSMenu *main = NSApp.mainMenu;
    for (NSMenuItem *top in main.itemArray) {
        // Match the item title OR its submenu title (they can differ)
        if (!([top.title isEqualToString:@"Plugins"] || [top.submenu.title isEqualToString:@"Plugins"]))
            continue;
        fprintf(g_log, "  walk: Plugins top found (%zu entries)\n", (size_t)top.submenu.itemArray.count);
        for (NSMenuItem *p in top.submenu.itemArray) {
            if (![p.title isEqualToString:pluginName]) continue;
            fprintf(g_log, "  walk: %s submenu found (%zu entries)\n", pluginName.UTF8String, (size_t)p.submenu.itemArray.count);
            for (NSMenuItem *cmd in p.submenu.itemArray) {
                if ([cmd.title isEqualToString:itemTitle]) {
                    const BOOL sent = [NSApp sendAction:cmd.action to:cmd.target from:cmd];
                    fprintf(g_log, "  walk: item found, action=%s target=%s sent=%d\n",
                            cmd.action ? sel_getName(cmd.action) : "(nil)",
                            cmd.target ? [[cmd.target description] UTF8String] : "(nil)", sent);
                    fflush(g_log);
                    return sent;
                }
            }
            fprintf(g_log, "  walk: item '%s' NOT in submenu\n", itemTitle.UTF8String);
        }
    }
    fflush(g_log);
    return NO;
}

static void runStep(int step) {
    switch (step) {
    case 0: {
        g_log = fopen(DIR_ "/qr-probe.log", "w");
        if (!g_log) return;
        // Fresh scratch tab via FILE_NEW, then select known text.
        npp(NPPM_MENUCOMMAND, 0, 41001 /*IDM_FILE_NEW*/);
        next(1, 1.0);
        break;
    }
    case 1: {
        sci(SCI_SETTEXT, 0, (intptr_t)"QRPROBE-HELLO-12345");
        sci(SCI_SELECTALL);
        P(clickPluginMenu(@"NppQrCode", @"Encode selection to QR code"),
          "menu item 'Encode selection to QR code' found and invoked");
        next(2, 1.5);
        break;
    }
    case 2: {
        NSWindow *w = qrWindow();
        P(w != nil, "'QR Code' panel is visible");
        if (w) {
            NSImageView *iv = findImageView(w.contentView);
            P(iv != nil, "panel holds an NSImageView");
            P(iv.image != nil && iv.image.size.width > 10,
              "preview image is non-empty");
            [w close];
        }
        // Drop the scratch tab without saving.
        sci(SCI_SETSAVEPOINT);
        npp(NPPM_MENUCOMMAND, 0, 41003 /*IDM_FILE_CLOSE*/);
        next(3, 1.0);
        break;
    }
    case 3: {
        char cfg[1024] = {0};
        npp(NPPM_GETPLUGINSCONFIGDIR, sizeof(cfg), (intptr_t)cfg);
        fprintf(g_log, "  config dir: %s\n", cfg);
        // The ini is written at NPPN_SHUTDOWN; at probe time just record
        // whether one already exists from a prior session (informational).
        std::string ini = std::string(cfg) + "/NppQrCode.ini";
        FILE *f = fopen(ini.c_str(), "r");
        fprintf(g_log, "  ini exists now: %s (final check after quit)\n",
                f ? "yes" : "no");
        if (f) fclose(f);
        fprintf(g_log, "RESULT: %s\n", g_fail == 0 ? "ALL PASS" : "FAILURES");
        fclose(g_log);
        g_log = nullptr;
        FILE *done = fopen(DIR_ "/qr-probe-done", "w");
        if (done) fclose(done);
        break;
    }
    }
}

static void noop(void) {}
static FuncItem g_items[1];

NPP_EXPORT void setInfo(struct NppData d) { g_npp = d; }
NPP_EXPORT const char *getName(void) { return "QrProbe"; }
NPP_EXPORT FuncItem *getFuncsArray(int *count) {
    strncpy(g_items[0]._itemName, "QrProbe noop", sizeof(g_items[0]._itemName) - 1);
    g_items[0]._pFunc = noop;
    *count = 1;
    return g_items;
}
NPP_EXPORT void beNotified(SCNotification *n) {
    if (n && n->nmhdr.code == NPPN_READY) {
        // 6 s: with a full plugin set installed the Plugins menu is built
        // noticeably after NPPN_READY (READY fires before TBMODIFICATION).
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(6.0 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ runStep(0); });
    }
}
NPP_EXPORT intptr_t messageProc(uint32_t, uintptr_t, intptr_t) { return 1; }
