#import "HubStatusMenu.h"
#import <QuartzCore/QuartzCore.h>

static const CGFloat kHubSMRowHeight = 32.0;
static const CGFloat kHubSMSeparatorHeight = 13.0;
static const CGFloat kHubSMRowInset = 6.0;
static const CGFloat kHubSMHeaderHeight = 42.0;
static const CGFloat kHubSMPadY = 6.0;

@interface HubStatusMenuPanel : NSPanel
@end

@implementation HubStatusMenuPanel
- (BOOL)canBecomeKeyWindow { return YES; }
- (BOOL)canBecomeMainWindow { return NO; }
@end

@interface HubStatusMenuNode : NSObject
@property (nonatomic, strong) HubStatusMenuPanel *panel;
@property (nonatomic, strong) HubContextMenuPanelView *root;
@property (nonatomic, strong) NSArray<HubContextMenuRowView *> *rows;
@property (nonatomic, assign) NSInteger level;
@end

@implementation HubStatusMenuNode
@end

static HubStatusMenu *sActiveStatusMenu = nil;

@interface HubStatusMenu () <NSWindowDelegate>
@end

@implementation HubStatusMenu {
    NSMutableArray<HubStatusMenuNode *> *_nodes;   // 0 = 主面板，其后依次为飞出子面板
    NSRect _anchorFrame;
    id _globalMonitor;
    id _localMonitor;
    id _resignObserver;
}

+ (void)toggleAnchoredToWindowFrame:(NSRect)anchorFrame
                              items:(NSArray<HubContextMenuItem *> *)items
                             header:(NSString *)headerTitle
                             detail:(NSString *)headerDetail {
    if (sActiveStatusMenu) {
        [sActiveStatusMenu dismiss];
        return;
    }
    if (items.count == 0) { return; }
    HubStatusMenu *menu = [[HubStatusMenu alloc] init];
    sActiveStatusMenu = menu;
    [menu presentItems:items header:headerTitle detail:headerDetail anchor:anchorFrame];
}

+ (BOOL)isShowing {
    return sActiveStatusMenu != nil;
}

+ (void)dismiss {
    [sActiveStatusMenu dismiss];
}

- (instancetype)init {
    self = [super init];
    if (self) { _nodes = [NSMutableArray array]; }
    return self;
}

- (void)configurePanel:(HubStatusMenuPanel *)panel {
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
}

- (HubStatusMenuNode *)buildNodeWithItems:(NSArray<HubContextMenuItem *> *)items
                                    header:(NSString *)headerTitle
                                    detail:(NSString *)headerDetail
                                     frame:(NSRect)frame
                                     level:(NSInteger)level {
    HubStatusMenuPanel *panel = [[HubStatusMenuPanel alloc] initWithContentRect:frame
                                                                      styleMask:(NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel)
                                                                        backing:NSBackingStoreBuffered
                                                                          defer:NO];
    [self configurePanel:panel];

    HubContextMenuPanelView *root = [[HubContextMenuPanelView alloc]
        initWithFrame:NSMakeRect(0, 0, frame.size.width, frame.size.height)];
    panel.contentView = root;

    HubStatusMenuNode *node = [[HubStatusMenuNode alloc] init];
    node.panel = panel;
    node.root = root;
    node.level = level;

    NSMutableArray<HubContextMenuRowView *> *rows = [NSMutableArray array];
    __weak HubStatusMenu *weakSelf = self;
    CGFloat yCursor = kHubSMPadY;
    if (headerTitle.length > 0) {
        HubContextMenuHeaderView *header = [[HubContextMenuHeaderView alloc]
            initWithFrame:NSMakeRect(0, yCursor, frame.size.width, kHubSMHeaderHeight)];
        header.title = headerTitle;
        header.detail = headerDetail;
        [root addSubview:header];
        yCursor += kHubSMHeaderHeight;

        HubContextMenuSeparatorView *sep = [[HubContextMenuSeparatorView alloc]
            initWithFrame:NSMakeRect(0, yCursor, frame.size.width, kHubSMSeparatorHeight)];
        [root addSubview:sep];
        yCursor += kHubSMSeparatorHeight;
    }
    for (HubContextMenuItem *item in items) {
        if (item.isSeparator) {
            HubContextMenuSeparatorView *sep = [[HubContextMenuSeparatorView alloc]
                initWithFrame:NSMakeRect(0, yCursor, frame.size.width, kHubSMSeparatorHeight)];
            [root addSubview:sep];
            yCursor += kHubSMSeparatorHeight;
            continue;
        }
        HubContextMenuRowView *row = [[HubContextMenuRowView alloc] initWithItem:item];
        row.frame = NSMakeRect(kHubSMRowInset, yCursor,
                               frame.size.width - kHubSMRowInset * 2.0, kHubSMRowHeight);
        HubContextMenuRowView *capturedRow = row;
        row.onActivate = ^(HubContextMenuItem *chosen) {
            [weakSelf activateItem:chosen fromRow:capturedRow];
        };
        [root addSubview:row];
        [rows addObject:row];
        yCursor += kHubSMRowHeight;
    }
    node.rows = rows;
    panel.delegate = self;
    return node;
}

- (BOOL)isChainPanel:(NSWindow *)window {
    if (!window) { return NO; }
    for (HubStatusMenuNode *node in _nodes) {
        if (node.panel == window) { return YES; }
    }
    return NO;
}

- (void)windowDidResignKey:(NSNotification *)notification {
    NSWindow *resigned = notification.object;
    if (![self isChainPanel:resigned]) { return; }
    __weak HubStatusMenu *weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        HubStatusMenu *strongSelf = weakSelf;
        if (!strongSelf || sActiveStatusMenu != strongSelf) { return; }
        NSWindow *key = NSApp.keyWindow;
        if ([strongSelf isChainPanel:key]) { return; }
        NSPoint p = [NSEvent mouseLocation];
        if (NSPointInRect(p, strongSelf->_anchorFrame)) { return; }
        if ([strongSelf pointInAnyPanel:p]) { return; }
        [strongSelf dismiss];
    });
}

- (HubStatusMenuNode *)nodeContainingRow:(HubContextMenuRowView *)row {
    for (HubStatusMenuNode *node in _nodes) {
        if ([node.rows containsObject:row]) { return node; }
    }
    return nil;
}

- (void)presentItems:(NSArray<HubContextMenuItem *> *)items
              header:(NSString *)headerTitle
              detail:(NSString *)headerDetail
              anchor:(NSRect)anchorFrame {
    _anchorFrame = anchorFrame;
    NSSize size = [HubContextMenu sizeForItems:items header:headerTitle detail:headerDetail];

    NSScreen *screen = nil;
    NSPoint anchorCenter = NSMakePoint(NSMidX(anchorFrame), NSMidY(anchorFrame));
    for (NSScreen *s in [NSScreen screens]) {
        if (NSPointInRect(anchorCenter, s.frame)) { screen = s; break; }
    }
    if (!screen) { screen = [NSScreen mainScreen] ?: [NSScreen screens].firstObject; }
    NSRect visible = screen ? screen.visibleFrame : NSMakeRect(0, 0, 1440, 900);

    CGFloat x = round(NSMidX(anchorFrame) - size.width / 2.0);
    if (x + size.width > NSMaxX(visible) - 8.0) { x = NSMaxX(visible) - 8.0 - size.width; }
    if (x < NSMinX(visible) + 8.0) { x = NSMinX(visible) + 8.0; }
    CGFloat top = NSMinY(anchorFrame) - 4.0;
    if (top > NSMaxY(visible) - 4.0) { top = NSMaxY(visible) - 4.0; }
    CGFloat y = top - size.height;
    if (y < NSMinY(visible) + 8.0) { y = NSMinY(visible) + 8.0; }

    NSRect frame = NSMakeRect(round(x), round(y), size.width, size.height);
    HubStatusMenuNode *mainNode = [self buildNodeWithItems:items
                                                    header:headerTitle
                                                    detail:headerDetail
                                                     frame:frame
                                                     level:0];
    [_nodes addObject:mainNode];

    // 用非激活面板（NonactivatingPanel）：不抢前台 App 的激活态，也能成为 key 窗口接住点击与 Esc
    mainNode.panel.alphaValue = 0.0;
    [mainNode.panel makeKeyAndOrderFront:nil];
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
        context.duration = 0.12;
        context.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
        [mainNode.panel.animator setAlphaValue:1.0];
    } completionHandler:nil];
    [self installMonitors];
}

- (void)activateItem:(HubContextMenuItem *)item fromRow:(HubContextMenuRowView *)row {
    if (item.submenu.count > 0) {
        [self toggleSubmenuForRow:row item:item];
        return;
    }
    HubContextMenuHandler handler = item.handler;
    if (!handler) { return; }
    [self dismiss];
    handler();
}

- (void)closeNodesBelowLevel:(NSInteger)level {
    while (_nodes.count > 0 && _nodes.lastObject.level >= level) {
        HubStatusMenuNode *node = _nodes.lastObject;
        for (HubContextMenuRowView *r in node.rows) { r.active = NO; }
        [node.panel orderOut:nil];
        [_nodes removeLastObject];
    }
    // 关上之后，仍开着的那层面板里原本标亮的「子菜单已展开」行也要恢复常态
    HubStatusMenuNode *parent = _nodes.lastObject;
    if (parent) {
        for (HubContextMenuRowView *r in parent.rows) { r.active = NO; }
    }
}

- (void)toggleSubmenuForRow:(HubContextMenuRowView *)row item:(HubContextMenuItem *)item {
    HubStatusMenuNode *parentNode = [self nodeContainingRow:row];
    if (!parentNode) { return; }
    if (row.isActive) {
        // 再点一次已经展开的分组：收起它的子面板
        [self closeNodesBelowLevel:parentNode.level + 1];
        return;
    }
    [self closeNodesBelowLevel:parentNode.level + 1];

    NSArray<HubContextMenuItem *> *children = item.submenu;
    NSSize size = [HubContextMenu sizeForItems:children header:nil detail:nil];
    NSScreen *screen = parentNode.panel.screen ?: [NSScreen mainScreen];
    NSRect visible = screen ? screen.visibleFrame : NSMakeRect(0, 0, 1440, 900);
    NSRect parentFrame = parentNode.panel.frame;

    NSRect rowInWindow = [row convertRect:row.bounds toView:nil];
    NSRect rowOnScreen = [parentNode.panel convertRectToScreen:rowInWindow];

    CGFloat x = NSMaxX(parentFrame) + 6.0;
    if (x + size.width > NSMaxX(visible) - 8.0) {
        // 右边放不下就翻到最左侧，避让整条菜单链（不能盖住主菜单）
        CGFloat chainMinX = NSMinX(_nodes.firstObject.panel.frame);
        x = chainMinX - size.width - 6.0;
    }
    if (x < NSMinX(visible) + 8.0) { x = NSMinX(visible) + 8.0; }
    if (x + size.width > NSMaxX(visible) - 8.0) { x = NSMaxX(visible) - 8.0 - size.width; }

    CGFloat top = NSMaxY(rowOnScreen) + 6.0;
    CGFloat y = top - size.height;
    if (y < NSMinY(visible) + 8.0) { y = NSMinY(visible) + 8.0; }
    if (y > NSMaxY(visible) - size.height - 8.0) { y = NSMaxY(visible) - size.height - 8.0; }

    NSRect frame = NSMakeRect(round(x), round(y), size.width, size.height);
    HubStatusMenuNode *child = [self buildNodeWithItems:children
                                                 header:nil
                                                 detail:nil
                                                  frame:frame
                                                  level:parentNode.level + 1];
    [_nodes addObject:child];
    row.active = YES;

    child.panel.alphaValue = 0.0;
    [child.panel orderFrontRegardless];
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
        context.duration = 0.10;
        context.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
        [child.panel.animator setAlphaValue:1.0];
    } completionHandler:nil];
}

- (BOOL)pointInAnyPanel:(NSPoint)point {
    for (HubStatusMenuNode *node in _nodes) {
        if (NSPointInRect(point, node.panel.frame)) { return YES; }
    }
    return NO;
}

- (void)installMonitors {
    __weak HubStatusMenu *weakSelf = self;
    _globalMonitor = [NSEvent addGlobalMonitorForEventsMatchingMask:
        (NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown | NSEventMaskOtherMouseDown)
        handler:^(NSEvent *event) {
            HubStatusMenu *strongSelf = weakSelf;
            if (!strongSelf) { return; }
            dispatch_async(dispatch_get_main_queue(), ^{
                if (sActiveStatusMenu != strongSelf) { return; }
                NSPoint p = [NSEvent mouseLocation];
                // 点状态项本身交给按钮 action 做 toggle，不在这里先收起
                if (NSPointInRect(p, strongSelf->_anchorFrame)) { return; }
                [strongSelf dismiss];
            });
        }];
    _localMonitor = [NSEvent addLocalMonitorForEventsMatchingMask:
        (NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown | NSEventMaskOtherMouseDown | NSEventMaskKeyDown)
        handler:^NSEvent *(NSEvent *event) {
            HubStatusMenu *strongSelf = weakSelf;
            if (!strongSelf || strongSelf->_nodes.count == 0) { return event; }
            if (event.type == NSEventTypeKeyDown) {
                if (event.keyCode == 53) { [strongSelf dismiss]; }
                return nil;
            }
            NSPoint p = [NSEvent mouseLocation];
            if (NSPointInRect(p, strongSelf->_anchorFrame)) { return event; }
            if (![strongSelf pointInAnyPanel:p]) {
                [strongSelf dismiss];
            }
            return event;
        }];
    _resignObserver = [[NSNotificationCenter defaultCenter]
        addObserverForName:NSApplicationDidResignActiveNotification
                    object:NSApp
                     queue:[NSOperationQueue mainQueue]
                usingBlock:^(NSNotification *note) {
                    HubStatusMenu *strongSelf = weakSelf;
                    if (!strongSelf) { return; }
                    if (NSPointInRect([NSEvent mouseLocation], strongSelf->_anchorFrame)) { return; }
                    [strongSelf dismiss];
                }];
}

- (void)dismiss {
    if (_nodes.count == 0 && !_globalMonitor && !_localMonitor) {
        if (sActiveStatusMenu == self) { sActiveStatusMenu = nil; }
        return;
    }
    [self removeMonitors];
    for (HubStatusMenuNode *node in _nodes) {
        for (HubContextMenuRowView *r in node.rows) { r.active = NO; }
        [node.panel orderOut:nil];
    }
    [_nodes removeAllObjects];
    if (sActiveStatusMenu == self) { sActiveStatusMenu = nil; }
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
    if (_resignObserver) {
        [[NSNotificationCenter defaultCenter] removeObserver:_resignObserver];
        _resignObserver = nil;
    }
}

@end