// 由 Sources/HolderGent.m 拆出（期 2，2026-11-25）。逻辑逐行搬运，仅换文件。

#import "HGCommon.h"
#import "Store.h"  // HubIconScale 要读 Store 里的图标缩放

const CGFloat kPanelWidth = 1160.0;
const CGFloat kMinPanelWidth = 620.0;
const CGFloat kPanelHeight = 560.0;

CGFloat HubMaxPanelWidth(void) {
    NSScreen *screen = [NSScreen mainScreen];
    CGFloat visible = screen ? NSWidth(screen.visibleFrame) : 1440.0;
    return MIN(1280.0, MAX(720.0, visible - 120.0));
}

const CGFloat kPanelRadius = 22.0;
const CGFloat kItemWidth = 114.0;
const CGFloat kItemHeight = 122.0;
const CGFloat kGridPadding = 10.0;
const CGFloat kGridSpacing = 8.0;
const CGFloat kPathBarHeight = 22.0;
const CGFloat kPathBarGap = 6.0;

#pragma mark - 配色（实色黑底：不透明、不透壁纸，条目无托底）

/// 底色：近黑深灰（#111214），实色不透明，不再透出背后壁纸
NSColor *HubPageColor(void) {
    return [NSColor colorWithSRGBRed:0.067 green:0.071 blue:0.078 alpha:1.0];
}
/// 底色不透明度：1.0 实色，毛玻璃透出被彻底盖住
CGFloat HubGlassTintAlpha(void) {
    return 1.0;
}
/// 玻璃上的一层白雾（按钮 / 输入框底）
NSColor *HubCardColor(void) {
    return [NSColor colorWithWhite:1.0 alpha:0.08];
}
/// 悬浮时更亮一点的白雾
NSColor *HubCardColorHover(void) {
    return [NSColor colorWithWhite:1.0 alpha:0.14];
}
/// 描边：深底上的细亮白线
NSColor *HubCardStroke(void) {
    return [NSColor colorWithWhite:1.0 alpha:0.12];
}
/// 网格条目默认底：极简无托底，透明，图标直接落在黑底上
NSColor *HubItemCardColor(void) {
    return [NSColor clearColor];
}
/// 网格条目默认描边：无托底即无边
NSColor *HubItemCardStroke(void) {
    return [NSColor clearColor];
}
/// 条目悬浮：极淡中性白微亮
NSColor *HubItemHoverColor(void) {
    return [NSColor colorWithWhite:1.0 alpha:0.08];
}
/// 条目选中：品牌青淡染底
NSColor *HubItemSelectedFill(void) {
    return [HubAccentTeal() colorWithAlphaComponent:0.10];
}
/// 主文字（深底近白）
NSColor *HubTextPrimary(void) {
    return [NSColor colorWithWhite:1.0 alpha:0.95];
}
/// 次要文字（深底浅灰）
NSColor *HubTextSecondary(void) {
    return [NSColor colorWithWhite:1.0 alpha:0.60];
}
/// 青色强调（进度条 / 选中 / 运行点）
NSColor *HubAccentTeal(void) {
    return [NSColor colorWithSRGBRed:0.21 green:0.78 blue:0.73 alpha:1.0];
}
/// 暖色强调（告警 / 拖放目标）
NSColor *HubAccentWarm(void) {
    return [NSColor colorWithSRGBRed:0.94 green:0.38 blue:0.23 alpha:1.0];
}

/// 圆角遮罩：让毛玻璃本体按圆角裁切（比 layer.cornerRadius 更干净，不会在四角发灰）
NSImage *HubRoundedMask(CGFloat radius) {
    CGFloat edge = radius * 2.0 + 2.0;
    NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(edge, edge)];
    [image lockFocus];
    [[NSColor blackColor] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(0, 0, edge, edge) xRadius:radius yRadius:radius] fill];
    [image unlockFocus];
    image.capInsets = NSEdgeInsetsMake(radius, radius, radius, radius);
    image.resizingMode = NSImageResizingModeStretch;
    return image;
}

NSString *const kHubDebugLog = @"/tmp/holdergent.log";

void HubLog(NSString *format, ...) {
    if (![[NSFileManager defaultManager] fileExistsAtPath:@"/tmp/holdergent-debug"]) { return; }
    va_list args;
    va_start(args, format);
    NSString *message = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    NSString *line = [NSString stringWithFormat:@"%@ %@\n", [NSDate date], message];
    NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath:kHubDebugLog];
    if (!handle) {
        [line writeToFile:kHubDebugLog atomically:YES encoding:NSUTF8StringEncoding error:NULL];
        return;
    }
    [handle seekToEndOfFile];
    [handle writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
    [handle closeFile];
}

#pragma mark - Store


#pragma mark - 度量与路径

/// 图标缩放（滑轨 0.65…1.6）。所有网格尺寸都从这里取，改滑轨即刻重排。
CGFloat HubIconScale(void) {
    CGFloat scale = Store.shared.iconScale;
    if (!(scale > 0.1)) { scale = 1.0; }
    return MAX(0.65, MIN(1.6, scale));
}

CGFloat HubItemWidth(void)  { return round(kItemWidth * HubIconScale()); }
CGFloat HubItemHeight(void) { return round(kItemHeight * HubIconScale()); }
CGFloat HubIconSide(void)   { return round(62.0 * HubIconScale()); }

/// 能不能「进到里面看」：.app / .bundle 的 isDirectory 也是 YES，但双击应当是打开而不是浏览
BOOL HubPathIsBrowsableDirectory(NSString *path) {
    if (path.length == 0) { return NO; }
    NSURL *url = [NSURL fileURLWithPath:path];
    NSNumber *isDir = nil;
    NSNumber *isPackage = nil;
    [url getResourceValue:&isDir forKey:NSURLIsDirectoryKey error:NULL];
    [url getResourceValue:&isPackage forKey:NSURLIsPackageKey error:NULL];
    return isDir.boolValue && !isPackage.boolValue;
}

/// 目标已存在时退让为「名字 2」「名字 3」…，避免拖入同名文件直接覆盖
NSString *HubAvailableDestination(NSString *directory, NSString *filename) {
    NSFileManager *fileManager = [NSFileManager defaultManager];
    NSString *candidate = [directory stringByAppendingPathComponent:filename];
    if (![fileManager fileExistsAtPath:candidate]) { return candidate; }
    NSString *base = filename.stringByDeletingPathExtension;
    NSString *ext = filename.pathExtension;
    for (NSInteger i = 2; i < 999; i++) {
        NSString *name = ext.length > 0
            ? [NSString stringWithFormat:@"%@ %ld.%@", base, (long)i, ext]
            : [NSString stringWithFormat:@"%@ %ld", base, (long)i];
        candidate = [directory stringByAppendingPathComponent:name];
        if (![fileManager fileExistsAtPath:candidate]) { return candidate; }
    }
    return [directory stringByAppendingPathComponent:[NSUUID UUID].UUIDString];
}

/// 路径条显示：~/ 缩写
NSString *HubDisplayPath(NSString *path) {
    if (path.length == 0) { return @""; }
    NSString *home = NSHomeDirectory();
    if ([path isEqualToString:home]) { return @"~"; }
    if ([path hasPrefix:[home stringByAppendingString:@"/"]]) {
        return [@"~" stringByAppendingString:[path substringFromIndex:home.length]];
    }
    return path;
}

NSString *HubFormatByteCount(long long bytes) {
    if (bytes <= 0) { return @""; }
    double kb = bytes / 1024.0;
    if (kb < 1024.0) { return [NSString stringWithFormat:@"%lld KB", (long long)round(kb)]; }
    double mb = kb / 1024.0;
    if (mb < 1024.0) { return [NSString stringWithFormat:@"%.1f MB", mb]; }
    double gb = mb / 1024.0;
    return [NSString stringWithFormat:@"%.2f GB", gb];
}

BOOL HubKeyIsFunctionKey(UInt32 keyCode) {
    switch (keyCode) {
        case kVK_F1: case kVK_F2: case kVK_F3: case kVK_F4: case kVK_F5: case kVK_F6:
        case kVK_F7: case kVK_F8: case kVK_F9: case kVK_F10: case kVK_F11: case kVK_F12:
        case kVK_F13: case kVK_F14: case kVK_F15: case kVK_F16: case kVK_F17:
        case kVK_F18: case kVK_F19: case kVK_F20:
            return YES;
        default:
            return NO;
    }
}

NSString *HubKeyName(UInt32 keyCode, NSString *characters) {
    switch (keyCode) {
        case kVK_F1: return @"F1";
        case kVK_F2: return @"F2";
        case kVK_F3: return @"F3";
        case kVK_F4: return @"F4";
        case kVK_F5: return @"F5";
        case kVK_F6: return @"F6";
        case kVK_F7: return @"F7";
        case kVK_F8: return @"F8";
        case kVK_F9: return @"F9";
        case kVK_F10: return @"F10";
        case kVK_F11: return @"F11";
        case kVK_F12: return @"F12";
        case kVK_F13: return @"F13";
        case kVK_F14: return @"F14";
        case kVK_F15: return @"F15";
        case kVK_F16: return @"F16";
        case kVK_F17: return @"F17";
        case kVK_F18: return @"F18";
        case kVK_F19: return @"F19";
        case kVK_F20: return @"F20";
        case kVK_LeftArrow: return @"←";
        case kVK_RightArrow: return @"→";
        case kVK_DownArrow: return @"↓";
        case kVK_UpArrow: return @"↑";
        case kVK_Space: return @"Space";
        case kVK_Return: return @"Return";
        case kVK_Tab: return @"Tab";
        case kVK_Delete: return @"Delete";
        case kVK_Escape: return @"Esc";
        case kVK_Home: return @"Home";
        case kVK_End: return @"End";
        case kVK_PageUp: return @"PageUp";
        case kVK_PageDown: return @"PageDown";
        case kVK_ANSI_Grave: return @"`";
        case kVK_ANSI_Minus: return @"-";
        case kVK_ANSI_Equal: return @"=";
        case kVK_ANSI_LeftBracket: return @"[";
        case kVK_ANSI_RightBracket: return @"]";
        case kVK_ANSI_Backslash: return @"\\";
        case kVK_ANSI_Semicolon: return @";";
        case kVK_ANSI_Quote: return @"'";
        case kVK_ANSI_Comma: return @",";
        case kVK_ANSI_Period: return @".";
        case kVK_ANSI_Slash: return @"/";
        default: break;
    }
    if (characters.length > 0) {
        return characters.uppercaseString;
    }
    return [NSString stringWithFormat:@"#%u", keyCode];
}

NSString *HubHotKeyDisplayWithName(NSString *name, UInt32 modifiers) {
    NSMutableString *text = [NSMutableString string];
    if (modifiers & controlKey) { [text appendString:@"⌃"]; }
    if (modifiers & optionKey) { [text appendString:@"⌥"]; }
    if (modifiers & shiftKey) { [text appendString:@"⇧"]; }
    if (modifiers & cmdKey) { [text appendString:@"⌘"]; }
    [text appendString:name];
    return text;
}

NSString *HubHotKeyDisplayString(UInt32 keyCode, UInt32 modifiers) {
    return HubHotKeyDisplayWithName(HubKeyName(keyCode, nil), modifiers);
}

#pragma mark - 左侧把手视图

/// 角标尺寸的唯一口径：绘制与窗口大小都从这里取，只调 scale 就整体缩放
HubHandleMetrics HubHandleMetricsForScale(CGFloat scale) {
    CGFloat s = MAX(0.7, MIN(1.8, scale));
    HubHandleMetrics m;
    m.thickness = MAX(5.0, round(8.0 * s));
    m.arm = MAX(56.0, round(104.0 * s));
    m.box = m.thickness + m.arm + 8.0;
    m.zoneThick = m.thickness + 8.0;   // 热区余量左右各 4pt
    return m;
}

/// 左侧抽屉把手：贴屏幕左缘中部的竖向药丸，尺寸固定（不随角标缩放）
HubSideHandleMetrics HubSideHandleMetricsMake(void) {
    HubSideHandleMetrics m;
    m.pillWidth = 6.0;       // 药丸宽（和 L 形角标 1.0 档臂粗同量级）
    m.pillHeight = 96.0;     // 药丸高
    m.windowWidth = 16.0;    // 贴左缘：药丸居中，左右各留 5pt 命中余量
    m.windowHeight = 112.0;  // 上下各留 8pt 命中余量
    return m;
}
