#import "HubContextMenu.h"
#import <QuartzCore/QuartzCore.h>

/* ---------------- 视觉参数（参考 ClearGent 自绘菜单：深色实心卡片，不叠任何半透明材质） ---------------- */

static const CGFloat kHubCMRowHeight = 32.0;
static const CGFloat kHubCMSeparatorHeight = 13.0;
static const CGFloat kHubCMRowInset = 6.0;       // 行相对卡片左右缩进
static const CGFloat kHubCMHeaderHeight = 42.0;
static const CGFloat kHubCMPadY = 6.0;
static const CGFloat kHubCMMinWidth = 236.0;
static const CGFloat kHubCMMaxWidth = 360.0;
static const CGFloat kHubCMCardRadius = 13.0;

static NSColor *HubCMAccent(void) {
    // 与 HolderGent 主强调色（青绿）一致
    return [NSColor colorWithSRGBRed:0.21 green:0.78 blue:0.73 alpha:1.0];
}

static NSColor *HubCMWarm(void) {
    // 危险操作悬停：暖橙红
    return [NSColor colorWithSRGBRed:0.94 green:0.38 blue:0.23 alpha:1.0];
}

static NSColor *HubCMWhite(CGFloat alpha) {
    return [NSColor colorWithWhite:1.0 alpha:alpha];
}

static NSFont *HubCMTitleFont(void) {
    return [NSFont systemFontOfSize:12.5 weight:NSFontWeightMedium];
}

static NSFont *HubCMDetailFont(void) {
    return [NSFont monospacedDigitSystemFontOfSize:10.5 weight:NSFontWeightRegular];
}

static NSFont *HubCMHeaderDetailFont(void) {
    return [NSFont systemFontOfSize:10.5 weight:NSFontWeightRegular];
}

/// SF Symbol 上色：NSImage 没有 contentTintColor，重画一遍再用 SourceAtop 填色
static NSImage *HubCMSymbolImage(NSString *name, CGFloat pt, NSColor *color) {
    if (name.length == 0) { return nil; }
    NSImage *base = [NSImage imageWithSystemSymbolName:name accessibilityDescription:nil];
    if (!base) { return nil; }
    NSImage *scaled = [base imageWithSymbolConfiguration:
        [NSImageSymbolConfiguration configurationWithPointSize:pt weight:NSFontWeightMedium]];
    if (!scaled) { scaled = base; }
    NSSize sz = scaled.size;
    if (sz.width <= 0.0 || sz.height <= 0.0) { return scaled; }
    return [NSImage imageWithSize:sz flipped:NO drawingHandler:^BOOL(NSRect r) {
        [scaled drawInRect:r fromRect:NSZeroRect operation:NSCompositingOperationSourceOver
                  fraction:1.0 respectFlipped:YES hints:nil];
        [color set];
        NSRectFillUsingOperation(r, NSCompositingOperationSourceAtop);
        return YES;
    }];
}

#pragma mark - 菜单项

@interface HubContextMenuItem ()
@property (nonatomic, copy, readwrite) NSString *title;
@property (nonatomic, copy, readwrite) NSString *symbol;
@property (nonatomic, copy, readwrite) NSString *detail;
@property (nonatomic, assign, readwrite, getter=isDestructive) BOOL destructive;
@property (nonatomic, assign, readwrite, getter=isSeparator) BOOL separator;
@property (nonatomic, copy, readwrite) NSArray<HubContextMenuItem *> *submenu;
@property (nonatomic, assign, readwrite) BOOL showsCheck;
@property (nonatomic, assign, readwrite, getter=isChecked) BOOL checked;
@property (nonatomic, copy, readwrite) HubContextMenuHandler handler;
@end

@implementation HubContextMenuItem

+ (instancetype)itemWithTitle:(NSString *)title
                       symbol:(NSString *)symbol
                      handler:(HubContextMenuHandler)handler {
    return [self itemWithTitle:title symbol:symbol detail:nil destructive:NO handler:handler];
}

+ (instancetype)itemWithTitle:(NSString *)title
                       symbol:(NSString *)symbol
                      detail:(NSString *)detail
                  destructive:(BOOL)destructive
                      handler:(HubContextMenuHandler)handler {
    HubContextMenuItem *item = [[HubContextMenuItem alloc] init];
    item.title = title ?: @"";
    item.symbol = symbol ?: @"";
    item.detail = detail.length > 0 ? detail : nil;
    item.destructive = destructive;
    item.enabled = YES;
    item.separator = NO;
    item.handler = handler;
    return item;
}

+ (instancetype)disabledItemWithTitle:(NSString *)title symbol:(NSString *)symbol {
    HubContextMenuItem *item = [self itemWithTitle:title symbol:symbol handler:nil];
    item.enabled = NO;
    return item;
}

+ (instancetype)submenuItemWithTitle:(NSString *)title
                              symbol:(NSString *)symbol
                            children:(NSArray<HubContextMenuItem *> *)children {
    HubContextMenuItem *item = [self itemWithTitle:title symbol:symbol handler:nil];
    item.submenu = children ?: @[];
    return item;
}

+ (instancetype)checkItemWithTitle:(NSString *)title
                            symbol:(NSString *)symbol
                           checked:(BOOL)checked
                           handler:(HubContextMenuHandler)handler {
    HubContextMenuItem *item = [self itemWithTitle:title symbol:symbol handler:handler];
    item.showsCheck = YES;
    item.checked = checked;
    return item;
}

+ (instancetype)separatorItem {
    HubContextMenuItem *item = [[HubContextMenuItem alloc] init];
    item.title = @"";
    item.symbol = @"";
    item.enabled = NO;
    item.separator = YES;
    return item;
}

@end

#pragma mark - 菜单行

@interface HubContextMenuRowView ()
@property (nonatomic, strong, readwrite) HubContextMenuItem *item;
@end

@implementation HubContextMenuRowView {
    BOOL _hovered;
    NSTrackingArea *_tracking;
}

- (instancetype)initWithItem:(HubContextMenuItem *)item {
    self = [super initWithFrame:NSZeroRect];
    if (!self) { return nil; }
    _item = item;
    return self;
}

- (BOOL)isFlipped { return YES; }

- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }

- (void)setHoveredForTest:(BOOL)hovered {
    _hovered = hovered;
    [self setNeedsDisplay:YES];
}

- (void)setActive:(BOOL)active {
    _active = active;
    [self setNeedsDisplay:YES];
}

- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (_tracking) { [self removeTrackingArea:_tracking]; }
    _tracking = [[NSTrackingArea alloc] initWithRect:self.bounds
                                             options:(NSTrackingMouseEnteredAndExited |
                                                      NSTrackingActiveAlways |
                                                      NSTrackingInVisibleRect)
                                               owner:self
                                            userInfo:nil];
    [self addTrackingArea:_tracking];
}

- (void)mouseEntered:(NSEvent *)event {
    if (!self.item.enabled) { return; }
    _hovered = YES;
    [self setNeedsDisplay:YES];
}

- (void)mouseExited:(NSEvent *)event {
    _hovered = NO;
    [self setNeedsDisplay:YES];
}

- (void)mouseUp:(NSEvent *)event {
    HubContextMenuItem *item = self.item;
    if (!item.enabled || item.isSeparator) { return; }
    if (!item.handler && item.submenu.count == 0) { return; }
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    if (!NSPointInRect(p, self.bounds)) { return; }
    if (self.onActivate) { self.onActivate(item); }
}

- (void)drawRect:(NSRect)dirtyRect {
    HubContextMenuItem *item = self.item;
    if (!item || item.isSeparator) { return; }
    NSRect b = self.bounds;
    BOOL enabled = item.enabled;
    BOOL hot = (_hovered || _active) && enabled;

    NSBezierPath *pill = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(b, 4.0, 1.0)
                                                        xRadius:7.0 yRadius:7.0];
    if (hot) {
        if (_active && !_hovered) {
            [[HubCMAccent() colorWithAlphaComponent:0.16] setFill];
        } else {
            [HubCMWhite(0.085) setFill];
        }
        [pill fill];
    }

    NSColor *titleColor = enabled
        ? (hot && item.destructive ? HubCMWarm() : [NSColor colorWithWhite:0.93 alpha:1.0])
        : [NSColor colorWithWhite:0.32 alpha:1.0];
    NSColor *iconColor = hot
        ? (item.destructive ? HubCMWarm() : HubCMAccent())
        : [titleColor colorWithAlphaComponent:0.85];

    // 悬停时左侧一道强调色短线，沿用主界面「选中」的视觉语言
    if (hot) {
        NSRect bar = NSMakeRect(NSMinX(b) + 4.0, round(NSMidY(b)) - 7.0, 2.0, 14.0);
        [(item.destructive ? HubCMWarm() : HubCMAccent()) setFill];
        [[NSBezierPath bezierPathWithRoundedRect:bar xRadius:1.0 yRadius:1.0] fill];
    }

    if (item.symbol.length) {
        NSImage *icon = HubCMSymbolImage(item.symbol, 12.5, iconColor);
        if (icon) {
            NSSize is = icon.size;
            [icon drawInRect:NSMakeRect(15.0, round(NSMidY(b) - is.height / 2.0), is.width, is.height)
                    fromRect:NSZeroRect
                   operation:NSCompositingOperationSourceOver
                    fraction:1.0
              respectFlipped:YES
                       hints:nil];
        }
    }

    NSDictionary *titleAttrs = @{
        NSFontAttributeName: HubCMTitleFont(),
        NSForegroundColorAttributeName: titleColor,
    };
    NSString *title = item.title ?: @"";
    CGFloat rightX = NSMaxX(b) - 15.0;

    // 右侧装饰从右往左依次排：子菜单箭头 → 勾选 → 快捷键等小字
    if (item.submenu.count > 0) {
        NSImage *chev = HubCMSymbolImage(@"chevron.right", 9.5,
                                         HubCMWhite(enabled ? 0.32 : 0.16));
        if (chev) {
            NSSize cs = chev.size;
            [chev drawInRect:NSMakeRect(rightX - cs.width, round(NSMidY(b) - cs.height / 2.0), cs.width, cs.height)
                    fromRect:NSZeroRect
                   operation:NSCompositingOperationSourceOver
                    fraction:1.0
              respectFlipped:YES
                       hints:nil];
        }
        rightX -= 15.0;
    }
    if (item.showsCheck) {
        if (item.checked) {
            NSColor *ckColor = enabled ? HubCMAccent() : [HubCMAccent() colorWithAlphaComponent:0.45];
            NSImage *ck = HubCMSymbolImage(@"checkmark", 11.0, ckColor);
            if (ck) {
                NSSize cs = ck.size;
                [ck drawInRect:NSMakeRect(rightX - cs.width, round(NSMidY(b) - cs.height / 2.0), cs.width, cs.height)
                        fromRect:NSZeroRect
                       operation:NSCompositingOperationSourceOver
                        fraction:1.0
                  respectFlipped:YES
                           hints:nil];
            }
        }
        rightX -= 18.0;
    }

    CGFloat titleX = 40.0;
    CGFloat titleAvail = rightX - titleX;
    if (titleAvail < 20.0) { titleAvail = 20.0; }
    NSSize th = [title sizeWithAttributes:titleAttrs];
    NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
    ps.lineBreakMode = NSLineBreakByTruncatingTail;
    NSMutableDictionary *tDrawAttrs = [titleAttrs mutableCopy];
    tDrawAttrs[NSParagraphStyleAttributeName] = ps;
    [title drawInRect:NSMakeRect(titleX, round(NSMidY(b) - th.height / 2.0), titleAvail, th.height)
       withAttributes:tDrawAttrs];

    CGFloat detailLeftX = rightX;
    if (item.detail.length > 0) {
        NSDictionary *dAttrs = @{
            NSFontAttributeName: HubCMDetailFont(),
            NSForegroundColorAttributeName: HubCMWhite(enabled ? 0.45 : 0.22),
        };
        NSSize ds = [item.detail sizeWithAttributes:dAttrs];
        detailLeftX = rightX - ds.width;
        [item.detail drawAtPoint:NSMakePoint(detailLeftX, round(NSMidY(b) - ds.height / 2.0))
                  withAttributes:dAttrs];
    }
    if (item.showsAccentDot && enabled) {
        CGFloat dot = 6.0;
        NSRect dotRect = NSMakeRect(round(detailLeftX - 12.0), round(NSMidY(b) - dot / 2.0), dot, dot);
        [HubCMAccent() setFill];
        [[NSBezierPath bezierPathWithOvalInRect:dotRect] fill];
    }
}

@end

#pragma mark - 分隔线 / 头部 / 卡片

@implementation HubContextMenuSeparatorView
- (BOOL)isFlipped { return YES; }
- (void)drawRect:(NSRect)dirtyRect {
    NSRect b = NSInsetRect(self.bounds, 18.0, 0.0);
    [HubCMWhite(0.075) setFill];
    NSRectFillUsingOperation(NSMakeRect(NSMinX(b), round(NSMidY(self.bounds)), b.size.width, 1.0),
                             NSCompositingOperationSourceOver);
}
@end

@implementation HubContextMenuHeaderView

- (BOOL)isFlipped { return YES; }

- (void)drawRect:(NSRect)dirtyRect {
    NSRect b = self.bounds;
    NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
    ps.lineBreakMode = NSLineBreakByTruncatingTail;
    CGFloat avail = NSWidth(b) - 21.0 - 18.0;

    if (self.title.length > 0) {
        NSDictionary *attrs = @{
            NSFontAttributeName: HubCMTitleFont(),
            NSForegroundColorAttributeName: [NSColor colorWithWhite:0.95 alpha:1.0],
            NSParagraphStyleAttributeName: ps,
        };
        [self.title drawInRect:NSMakeRect(21.0, 6.0, avail, 16.0) withAttributes:attrs];
    }
    if (self.detail.length > 0) {
        NSDictionary *attrs = @{
            NSFontAttributeName: HubCMHeaderDetailFont(),
            NSForegroundColorAttributeName: HubCMWhite(0.42),
            NSParagraphStyleAttributeName: ps,
        };
        [self.detail drawInRect:NSMakeRect(21.0, 24.0, avail, 14.0) withAttributes:attrs];
    }
}

@end

@implementation HubContextMenuPanelView
- (BOOL)isFlipped { return YES; }

- (void)drawRect:(NSRect)dirtyRect {
    NSRect b = NSInsetRect(self.bounds, 0.5, 0.5);
    NSBezierPath *card = [NSBezierPath bezierPathWithRoundedRect:b
                                                        xRadius:kHubCMCardRadius
                                                        yRadius:kHubCMCardRadius];
    // 上浅下深的不透明深色（alpha=1），不叠任何半透明材质
    NSGradient *fill = [[NSGradient alloc]
        initWithStartingColor:[NSColor colorWithSRGBRed:0.086 green:0.090 blue:0.106 alpha:1.0]
                  endingColor:[NSColor colorWithSRGBRed:0.043 green:0.047 blue:0.059 alpha:1.0]];
    [NSGraphicsContext saveGraphicsState];
    [card addClip];
    [fill drawFromPoint:NSMakePoint(NSMidX(b), NSMinY(b))
                toPoint:NSMakePoint(NSMidX(b), NSMaxY(b))
                options:0];
    [NSGraphicsContext restoreGraphicsState];

    [HubCMWhite(0.12) setStroke];
    card.lineWidth = 1.0;
    [card stroke];
}
@end

#pragma mark - 面板窗口

@interface HubContextMenuPanel : NSPanel
@end

@implementation HubContextMenuPanel
- (BOOL)canBecomeKeyWindow { return YES; }
- (BOOL)canBecomeMainWindow { return NO; }
@end

#pragma mark - 菜单控制器

static HubContextMenu *sActiveMenu = nil;

@interface HubContextMenu () <NSWindowDelegate>
@end

@implementation HubContextMenu {
    HubContextMenuPanel *_panel;
    NSWindow *_previousKeyWindow;
    id _globalMonitor;
    id _localMonitor;
}

static NSArray<HubContextMenuItem *> *HubCMNormalizedItems(NSArray<HubContextMenuItem *> *items) {
    NSMutableArray<HubContextMenuItem *> *out = [NSMutableArray array];
    for (HubContextMenuItem *item in items) {
        if (!item) { continue; }
        if (item.isSeparator) {
            if (out.count == 0 || out.lastObject.isSeparator) { continue; }
        }
        [out addObject:item];
    }
    while (out.count > 0 && out.lastObject.isSeparator) { [out removeLastObject]; }
    return out;
}

+ (NSSize)sizeForItems:(NSArray<HubContextMenuItem *> *)rawItems
                header:(NSString *)headerTitle
                detail:(NSString *)headerDetail {
    NSArray<HubContextMenuItem *> *items = HubCMNormalizedItems(rawItems);
    NSDictionary *tAttrs = @{ NSFontAttributeName: HubCMTitleFont() };
    NSDictionary *dAttrs = @{ NSFontAttributeName: HubCMDetailFont() };
    NSDictionary *hAttrs = @{ NSFontAttributeName: HubCMHeaderDetailFont() };

    CGFloat contentW = kHubCMMinWidth;
    if (headerTitle.length > 0) {
        CGFloat tw = [headerTitle sizeWithAttributes:tAttrs].width;
        CGFloat dw = headerDetail.length > 0 ? [headerDetail sizeWithAttributes:hAttrs].width : 0.0;
        contentW = MAX(contentW, 21.0 + MAX(tw, dw) + 18.0);
    }
    for (HubContextMenuItem *item in items) {
        if (item.isSeparator) { continue; }
        CGFloat tw = [item.title sizeWithAttributes:tAttrs].width;
        CGFloat dw = item.detail.length > 0 ? [item.detail sizeWithAttributes:dAttrs].width : 0.0;
        CGFloat extra = (item.submenu.count > 0 ? 15.0 : 0.0) + (item.showsCheck ? 18.0 : 0.0)
                        + (item.showsAccentDot ? 12.0 : 0.0);
        CGFloat w = kHubCMRowInset * 2.0 + 40.0 + tw + (dw > 0.0 ? 14.0 + dw : 0.0) + extra + 15.0;
        contentW = MAX(contentW, w);
    }
    CGFloat width = MIN(kHubCMMaxWidth, MAX(kHubCMMinWidth, ceil(contentW)));
    CGFloat height = kHubCMPadY * 2.0;
    if (headerTitle.length > 0) { height += kHubCMHeaderHeight + kHubCMSeparatorHeight; }
    for (HubContextMenuItem *item in items) {
        height += item.isSeparator ? kHubCMSeparatorHeight : kHubCMRowHeight;
    }
    return NSMakeSize(width, ceil(height));
}

+ (void)popUpItems:(NSArray<HubContextMenuItem *> *)items
            header:(NSString *)headerTitle
            detail:(NSString *)headerDetail
     atScreenPoint:(NSPoint)point {
    NSArray<HubContextMenuItem *> *normalized = HubCMNormalizedItems(items);
    if (normalized.count == 0) { return; }
    if (sActiveMenu) { [sActiveMenu dismissRestoringKey:NO]; }
    HubContextMenu *menu = [[HubContextMenu alloc] init];
    sActiveMenu = menu;
    [menu presentWithItems:normalized header:headerTitle detail:headerDetail at:point];
}

+ (BOOL)isShowing {
    return sActiveMenu != nil && sActiveMenu->_panel != nil;
}

+ (void)dismiss {
    [sActiveMenu dismissRestoringKey:NO];
}

- (void)presentWithItems:(NSArray<HubContextMenuItem *> *)items
                  header:(NSString *)headerTitle
                  detail:(NSString *)headerDetail
                      at:(NSPoint)point {
    NSSize size = [HubContextMenu sizeForItems:items header:headerTitle detail:headerDetail];

    NSScreen *screen = nil;
    for (NSScreen *s in [NSScreen screens]) {
        if (NSPointInRect(point, s.frame)) { screen = s; break; }
    }
    if (!screen) { screen = [NSScreen mainScreen] ?: [NSScreen screens].firstObject; }
    NSRect visible = screen ? screen.visibleFrame : NSMakeRect(0, 0, 1440, 900);

    CGFloat x = point.x;
    CGFloat top = point.y;
    if (x + size.width > NSMaxX(visible) - 8.0) { x = NSMaxX(visible) - 8.0 - size.width; }
    if (x < NSMinX(visible) + 8.0) { x = NSMinX(visible) + 8.0; }
    if (top > NSMaxY(visible) - 8.0) { top = NSMaxY(visible) - 8.0; }
    CGFloat y = top - size.height;
    if (y < NSMinY(visible) + 8.0) { y = NSMinY(visible) + 8.0; }

    NSRect frame = NSMakeRect(round(x), round(y), size.width, size.height);
    HubContextMenuPanel *panel = [[HubContextMenuPanel alloc]
        initWithContentRect:frame
                  styleMask:NSWindowStyleMaskBorderless
                    backing:NSBackingStoreBuffered
                      defer:NO];
    panel.opaque = NO;
    panel.backgroundColor = [NSColor clearColor];
    panel.hasShadow = YES;
    panel.level = NSPopUpMenuWindowLevel;
    panel.hidesOnDeactivate = NO;
    panel.movableByWindowBackground = NO;
    panel.releasedWhenClosed = NO;
    panel.animationBehavior = NSWindowAnimationBehaviorNone;
    panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces |
                               NSWindowCollectionBehaviorFullScreenAuxiliary |
                               NSWindowCollectionBehaviorStationary;
    panel.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];

    HubContextMenuPanelView *root = [[HubContextMenuPanelView alloc]
        initWithFrame:NSMakeRect(0, 0, size.width, size.height)];
    panel.contentView = root;

    __weak HubContextMenu *weakSelf = self;
    CGFloat yCursor = kHubCMPadY;
    if (headerTitle.length > 0) {
        HubContextMenuHeaderView *header = [[HubContextMenuHeaderView alloc]
            initWithFrame:NSMakeRect(0, yCursor, size.width, kHubCMHeaderHeight)];
        header.title = headerTitle;
        header.detail = headerDetail;
        [root addSubview:header];
        yCursor += kHubCMHeaderHeight;

        HubContextMenuSeparatorView *sep = [[HubContextMenuSeparatorView alloc]
            initWithFrame:NSMakeRect(0, yCursor, size.width, kHubCMSeparatorHeight)];
        [root addSubview:sep];
        yCursor += kHubCMSeparatorHeight;
    }
    for (HubContextMenuItem *item in items) {
        if (item.isSeparator) {
            HubContextMenuSeparatorView *sep = [[HubContextMenuSeparatorView alloc]
                initWithFrame:NSMakeRect(0, yCursor, size.width, kHubCMSeparatorHeight)];
            [root addSubview:sep];
            yCursor += kHubCMSeparatorHeight;
        } else {
            HubContextMenuRowView *row = [[HubContextMenuRowView alloc] initWithItem:item];
            row.frame = NSMakeRect(kHubCMRowInset, yCursor, size.width - kHubCMRowInset * 2.0, kHubCMRowHeight);
            row.onActivate = ^(HubContextMenuItem *chosen) {
                [weakSelf activateItem:chosen];
            };
            [root addSubview:row];
            yCursor += kHubCMRowHeight;
        }
    }

    _panel = panel;
    panel.delegate = self;
    _previousKeyWindow = [NSApp keyWindow];

    [NSApp activateIgnoringOtherApps:YES];
    panel.alphaValue = 0.0;
    [panel makeKeyAndOrderFront:nil];
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
        context.duration = 0.12;
        context.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
        [panel.animator setAlphaValue:1.0];
    } completionHandler:nil];

    [self installMonitors];
}

- (void)installMonitors {
    __weak HubContextMenu *weakSelf = self;
    _globalMonitor = [NSEvent addGlobalMonitorForEventsMatchingMask:
        (NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown | NSEventMaskOtherMouseDown)
        handler:^(NSEvent *event) {
            HubContextMenu *strongSelf = weakSelf;
            if (!strongSelf) { return; }
            dispatch_async(dispatch_get_main_queue(), ^{
                [strongSelf dismissRestoringKey:NO];
            });
        }];
    _localMonitor = [NSEvent addLocalMonitorForEventsMatchingMask:
        (NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown | NSEventMaskOtherMouseDown | NSEventMaskKeyDown)
        handler:^NSEvent *(NSEvent *event) {
            HubContextMenu *strongSelf = weakSelf;
            if (!strongSelf || !strongSelf->_panel) { return event; }
            if (event.type == NSEventTypeKeyDown) {
                if (event.keyCode == 53) { [strongSelf dismissRestoringKey:NO]; }
                return nil;
            }
            NSPoint p = [NSEvent mouseLocation];
            if (!NSPointInRect(p, strongSelf->_panel.frame)) {
                [strongSelf dismissRestoringKey:YES];
                return event;
            }
            return event;
        }];
}

- (void)removeMonitors {
    if (_globalMonitor) {
        [NSEvent removeMonitor:_globalMonitor];
        _globalMonitor = nil;
    }
    if (_localMonitor) {
        [NSEvent removeMonitor:_localMonitor];
        _localMonitor = nil;
    }
}

- (void)dismissRestoringKey:(BOOL)restoreKey {
    if (!_panel) { return; }
    HubContextMenuPanel *panel = _panel;
    _panel = nil;
    [self removeMonitors];
    panel.delegate = nil;
    [panel orderOut:nil];

    NSWindow *previous = _previousKeyWindow;
    _previousKeyWindow = nil;
    if (sActiveMenu == self) { sActiveMenu = nil; }
    if (restoreKey && previous && previous != panel && previous.isVisible) {
        [previous makeKeyWindow];
    }
}

- (void)activateItem:(HubContextMenuItem *)item {
    HubContextMenuHandler handler = item.handler;
    [self dismissRestoringKey:YES];
    if (handler) { handler(); }
}

#pragma mark - NSWindowDelegate

- (void)windowDidResignKey:(NSNotification *)notification {
    if (notification.object == _panel) {
        [self dismissRestoringKey:NO];
    }
}

@end