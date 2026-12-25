// QrPlugin.mm — NppQrCode plugin shell for Nextpad++ (macOS).
// Clean-room macOS counterpart of the Windows NppQrCode plugin by
// Vladimir Korobenkov / Robert Di Pardo.
#import <Cocoa/Cocoa.h>
#include "Scintilla.h"
#include "NppPluginInterfaceMac.h"
#import "QrEngine.h"
#import "QrPanel.h"
#include <string>

static NppData g_npp;
static FuncItem g_items[3];
static BOOL g_followDark = NO;
static QrPanelSettings g_settings = {0, 1, 4, 4, 0x000000, 0xFFFFFF};

static intptr_t nppSend(uint32_t msg, uintptr_t w = 0, intptr_t l = 0) {
    return g_npp._sendMessage(g_npp._nppHandle, msg, w, l);
}

static uintptr_t currentScintilla(void) {
    int which = 0;
    nppSend(NPPM_GETCURRENTSCINTILLA, 0, (intptr_t)&which);
    return which == 1 ? g_npp._scintillaSecondHandle : g_npp._scintillaMainHandle;
}

// ── INI (same keys as the Windows plugin's NppQrCode64.ini) ──────────────

static NSString *iniPath(void) {
    char buf[1024] = {0};
    nppSend(NPPM_GETPLUGINSCONFIGDIR, sizeof(buf), (intptr_t)buf);
    if (!buf[0]) return nil;
    return [NSString stringWithFormat:@"%s/NppQrCode.ini", buf];
}

static NSMutableDictionary<NSString *, NSMutableDictionary *> *iniLoad(void) {
    NSMutableDictionary *ini = [NSMutableDictionary dictionary];
    NSString *p = iniPath();
    if (!p) return ini;
    NSString *s = [NSString stringWithContentsOfFile:p
                                            encoding:NSUTF8StringEncoding error:nil];
    NSMutableDictionary *section = nil;
    for (NSString *rawLine in [s componentsSeparatedByString:@"\n"]) {
        NSString *line = [rawLine stringByTrimmingCharactersInSet:
                          NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (line.length == 0 || [line hasPrefix:@";"]) continue;
        if ([line hasPrefix:@"["] && [line hasSuffix:@"]"]) {
            NSString *name = [line substringWithRange:NSMakeRange(1, line.length - 2)];
            section = ini[name] = [NSMutableDictionary dictionary];
        } else if (section) {
            NSRange eq = [line rangeOfString:@"="];
            if (eq.location != NSNotFound) {
                section[[line substringToIndex:eq.location]] =
                    [line substringFromIndex:eq.location + 1];
            }
        }
    }
    return ini;
}

static void iniSave(NSDictionary<NSString *, NSDictionary *> *ini) {
    NSString *p = iniPath();
    if (!p) return;
    NSMutableString *out = [NSMutableString string];
    for (NSString *sec in [ini.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        [out appendFormat:@"[%@]\n", sec];
        NSDictionary *kv = ini[sec];
        for (NSString *k in [kv.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
            [out appendFormat:@"%@=%@\n", k, kv[k]];
        }
        [out appendString:@"\n"];
    }
    [out writeToFile:p atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

static int iniInt(NSDictionary *ini, NSString *sec, NSString *key, int fallback) {
    NSString *v = ini[sec][key];
    return v ? v.intValue : fallback;
}

static void loadSettings(void) {
    NSDictionary *ini = iniLoad();
    g_settings.encoding = iniInt(ini, @"QR_CODE_SETTINGS", @"Encoding", 0);
    g_settings.eccIndex = iniInt(ini, @"QR_CODE_SETTINGS", @"ErrorCorrectionLevel", 1);
    g_settings.quietZone = iniInt(ini, @"QR_CODE_SETTINGS", @"QuietZone", 4);
    g_settings.scale = iniInt(ini, @"QR_CODE_SETTINGS", @"Pixels", 4);
    g_settings.fgColor = (uint32_t)iniInt(ini, @"QR_CODE_SETTINGS", @"Foreground", 0x000000);
    g_settings.bgColor = (uint32_t)iniInt(ini, @"QR_CODE_SETTINGS", @"Background", 0xFFFFFF);
    g_followDark = iniInt(ini, @"QR_FORM_OPTIONS", @"DarkMode", 0) != 0;
}

static void saveSettings(void) {
    QrPanelReadSettings(&g_settings);
    NSDictionary *ini = @{
        @"QR_CODE_SETTINGS": @{
            @"Encoding": @(g_settings.encoding).stringValue,
            @"ErrorCorrectionLevel": @(g_settings.eccIndex).stringValue,
            @"QuietZone": @(g_settings.quietZone).stringValue,
            @"Pixels": @(g_settings.scale).stringValue,
            @"Foreground": @(g_settings.fgColor).stringValue,
            @"Background": @(g_settings.bgColor).stringValue,
        },
        @"QR_FORM_OPTIONS": @{
            @"DarkMode": g_followDark ? @"1" : @"0",
        },
    };
    iniSave(ini);
}

// ── Commands ─────────────────────────────────────────────────────────────

static void alertMsg(NSString *msg) {
    NSAlert *a = [NSAlert new];
    a.messageText = @"NppQrCode";
    a.informativeText = msg;
    [a runModal];
}

static std::string selectedText(void) {
    uintptr_t sci = currentScintilla();
    // Scintilla 5: SCI_GETSELTEXT(0,0) returns the length WITHOUT the NUL.
    intptr_t len = g_npp._sendMessage(sci, SCI_GETSELTEXT, 0, 0);
    if (len <= 0) return {};
    std::string buf((size_t)len + 1, '\0');
    g_npp._sendMessage(sci, SCI_GETSELTEXT, 0, (intptr_t)buf.data());
    buf.resize((size_t)len);
    return buf;
}

static void cmdEncodeSelection(void) {
    std::string sel = selectedText();
    // Trim trailing whitespace, as upstream does.
    while (!sel.empty() && (sel.back() == ' ' || sel.back() == '\t' ||
                            sel.back() == '\r' || sel.back() == '\n'))
        sel.pop_back();
    if (sel.empty()) {
        alertMsg(@"Please, select text before using");
        return;
    }
    if ((int)sel.size() > kQrMaxInputBytes) {
        alertMsg(@"Cannot encode that much text! Try a smaller selection.");
        return;
    }
    NSString *text = [NSString stringWithUTF8String:sel.c_str()];
    if (!text) {
        alertMsg(@"The selection is not valid UTF-8 text.");
        return;
    }
    QrPanelApplySettings(&g_settings);
    QrPanelSetFollowDarkTheme(g_followDark);
    QrPanelShow(text);
}

static void cmdToggleDarkTheme(void) {
    g_followDark = !g_followDark;
    nppSend(NPPM_SETMENUITEMCHECK, (uintptr_t)g_items[1]._cmdID, g_followDark);
    QrPanelSetFollowDarkTheme(g_followDark);
}

static void cmdAbout(void) {
    NSAlert *a = [NSAlert new];
    a.messageText = @"About NppQrCode";
    a.informativeText =
        @"Version 1.0.0 (macOS)\n\n"
        @"Encodes the selected text as a QR code (CoreImage CIQRCodeGenerator).\n\n"
        @"macOS port by Andrew Letov — a clean-room rewrite of the Windows "
        @"NppQrCode plugin:\n"
        @"© 2018 Vladimir Korobenkov\n"
        @"© 2023-2026 Robert Di Pardo\n\n"
        @"Click OK to view the project on GitHub";
    [a addButtonWithTitle:@"OK"];
    [a addButtonWithTitle:@"Cancel"];
    if ([a runModal] == NSAlertFirstButtonReturn) {
        [NSWorkspace.sharedWorkspace openURL:
         [NSURL URLWithString:@"https://github.com/nextpad-plus-plus-plugins/NppQrCode.macos"]];
    }
}

// ── Plugin exports ───────────────────────────────────────────────────────

NPP_EXPORT void setInfo(struct NppData d) {
    g_npp = d;
}

NPP_EXPORT const char *getName(void) {
    return "NppQrCode";
}

NPP_EXPORT FuncItem *getFuncsArray(int *count) {
    strncpy(g_items[0]._itemName, "Encode selection to QR code",
            NPP_MENU_ITEM_SIZE - 1);
    g_items[0]._pFunc = cmdEncodeSelection;
    strncpy(g_items[1]._itemName, "Follow dark theme", NPP_MENU_ITEM_SIZE - 1);
    g_items[1]._pFunc = cmdToggleDarkTheme;
    strncpy(g_items[2]._itemName, "About...", NPP_MENU_ITEM_SIZE - 1);
    g_items[2]._pFunc = cmdAbout;
    *count = 3;
    return g_items;
}

NPP_EXPORT void beNotified(SCNotification *n) {
    if (!n) return;
    switch (n->nmhdr.code) {
        case NPPN_READY:
            loadSettings();
            nppSend(NPPM_SETMENUITEMCHECK, (uintptr_t)g_items[1]._cmdID, g_followDark);
            break;
        case NPPN_TBMODIFICATION:
            // lParam NULL → the host loads toolbar.png / toolbar_dark.png
            // from this plugin's install folder.
            nppSend(NPPM_ADDTOOLBARICON_FORDARKMODE, (uintptr_t)g_items[0]._cmdID, 0);
            break;
        case NPPN_SHUTDOWN:
            saveSettings();
            QrPanelClose();
            break;
        case NPPN_DARKMODECHANGED:
            // AppKit adapts on its own; nothing to restyle while following,
            // and a forced-Aqua panel stays forced.
            break;
    }
}

NPP_EXPORT intptr_t messageProc(uint32_t, uintptr_t, intptr_t) {
    return 1;
}
