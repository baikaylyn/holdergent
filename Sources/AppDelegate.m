// 由 Sources/HolderGent.m 拆出（期 2，2026-11-25）。逻辑逐行搬运，仅换文件。

#import "AppDelegate.h"
#import "HGCommon.h"
#import "Store.h"
#import "HubPanelController.h"
#import "MouseTap.h"
#import "HotKeyCenter.h"
#import "HotKeyRecorderView.h"
#import "LeftHandleView.h"
#import "HubTabButton.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

@interface HubPanelController (KeyboardForward)
- (BOOL)handlePanelKeyDown:(NSEvent *)event;
- (void)focusSearchField;
@end

@interface AppDelegate ()
- (void)addItems;
- (void)rebuildMenu;
- (void)setupStatusItem;
- (void)resetPanelSize;
- (void)editHotKey;
- (void)editItemHotKey:(NSDictionary *)item;
- (void)registerItemHotKeyBinding:(NSDictionary *)binding;
- (void)resyncItemHotKeys;
- (NSDictionary *)findItemWithID:(NSString *)itemID;
- (void)openItemWithID:(NSString *)itemID;
- (void)alertHotKeyOccupied;
- (void)rebuildLeftHandles;
- (void)startHotCornerWatch;
- (void)applyHandleScale:(CGFloat)scale;
@end
static NSNumber *HubScreenKey(NSScreen *screen) {
    NSNumber *number = screen.deviceDescription[@"NSScreenNumber"];
    return number ?: @(0);
}

@implementation AppDelegate {
    NSStatusItem *_statusItem;
    HubPanelController *_panel;
    MouseTap *_mouseTap;
    HotKeyCenter *_hotKeys;
    NSPanel *_hotKeyPanel;
    HotKeyRecorderView *_hotKeyRecorder;
    // 当前录制面板编辑的条目：nil 表示编辑全局呼出热键
    NSString *_hotKeyEditItemID;
    NSDictionary *_hotKeyEditItem;
    // 每块屏一组把手：key 是 NSScreen 的 displayNumber
    // 全集面板（展示 + 两条热区）用于显隐 / 透明度遍历；展示面板恒全穿透，鼠标只落在两条窄热区上
    NSMutableDictionary<NSNumber *, NSArray<NSPanel *> *> *_handlePanels;
    NSMutableDictionary<NSNumber *, NSArray<LeftHandleView *> *> *_handleViews;
    NSMutableDictionary<NSNumber *, NSArray<NSPanel *> *> *_zonePanels;
    NSMutableDictionary<NSNumber *, NSArray<LeftHandleView *> *> *_zoneViews;
    id _globalMonitor;
    id _localKeyMonitor;
    id _screenObserver;
    // 左下角触发
    NSTimer *_cornerTimer;
    BOOL _cornerArmed;
    CFTimeInterval _cornerEnteredAt;
    // 离开面板框自动收起：刚弹出的宽限截止时刻，避免弹出瞬间鼠标还在框外被立刻关掉
    CFTimeInterval _hoverGraceUntil;
    // 弹出后鼠标是否曾进入过面板框（触发角弹出时鼠标还在角落，未进框前不算「离开」）
    BOOL _hasEnteredPanel;
    // 连续落在框外的轮询次数：滞回防抖，避免贴边抖动误收
    NSInteger _outsideStreak;
    // 本次面板弹出的时刻：未进过面板时给一段移入窗口，超时仍在外才收起
    CFTimeInterval _shownAt;
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    _panel = [[HubPanelController alloc] init];
    __weak typeof(self) weakSelf = self;
    _panel.onAddRequest = ^{ [weakSelf addItems]; };
    _panel.onWorkspaceChange = ^(NSInteger index) { [weakSelf rebuildMenu]; };
    _panel.onBindHotKey = ^(NSDictionary *item) { [weakSelf editItemHotKey:item]; };
    _panel.onHotKeyBindingChanged = ^(NSString *itemID) {
        AppDelegate *strongSelf = weakSelf;
        [strongSelf->_hotKeys unregisterOwner:itemID];
    };
    _panel.onContentReloaded = ^{ [weakSelf resyncItemHotKeys]; };
    _panel.onPresentationChange = ^(BOOL shown) {
        AppDelegate *strongSelf = weakSelf;
        [strongSelf showHandles:!shown animated:YES];
        if (shown) {
            CFTimeInterval now = CACurrentMediaTime();
            strongSelf->_hoverGraceUntil = now + 0.6;
            strongSelf->_shownAt = now;
            strongSelf->_hasEnteredPanel = NO;
            strongSelf->_outsideStreak = 0;
        } else {
            strongSelf->_hoverGraceUntil = 0;
            strongSelf->_shownAt = 0;
            strongSelf->_hasEnteredPanel = NO;
            strongSelf->_outsideStreak = 0;
        }
    };

    _mouseTap = [[MouseTap alloc] init];
    _mouseTap.onHold = ^{
        AppDelegate *strongSelf = weakSelf;
        [strongSelf->_panel show];
    };
    _mouseTap.onTap = ^{
        AppDelegate *strongSelf = weakSelf;
        [strongSelf->_panel hideIfVisible];
    };
    _mouseTap.onDoubleTapOption = ^{
        AppDelegate *strongSelf = weakSelf;
        if (strongSelf->_panel.isVisible) { [strongSelf->_panel hide]; } else { [strongSelf->_panel show]; }
    };
    BOOL tapStarted = [_mouseTap start];

    _hotKeys = [[HotKeyCenter alloc] init];
    _hotKeys.onTrigger = ^{
        AppDelegate *strongSelf = weakSelf;
        if (!strongSelf) { return; }
        if (strongSelf->_panel.isVisible) { [strongSelf->_panel hide]; } else { [strongSelf->_panel show]; }
    };
    // 全局呼出热键
    [_hotKeys registerOwner:@"__panel__"
                    keyCode:Store.shared.hotKeyCode
                  modifiers:Store.shared.hotKeyModifiers
                    trigger:nil];
    // 重注册已绑定的条目热键
    for (NSDictionary *binding in Store.shared.allHotKeyBoundItems) {
        [self registerItemHotKeyBinding:binding];
    }

    [self setupStatusItem];
    [self setupLeftHandle];
    [self startHotCornerWatch];

    // /tmp/holdergent-nohide 存在时不装「点外面即收起」，方便截图/联调
    if (![[NSFileManager defaultManager] fileExistsAtPath:@"/tmp/holdergent-nohide"]) {
        _globalMonitor = [NSEvent addGlobalMonitorForEventsMatchingMask:(NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown | NSEventMaskOtherMouseDown)
                                                               handler:^(NSEvent *event) {
            AppDelegate *strongSelf = weakSelf;
            if (!strongSelf) { return; }
            // 点角标本身不算「点外面」：面板刚从角落浮现时，角标区域可能落在面板
            // 左边界之外（面板 x=14，角标 x=0..120），全局监听会和角标的 mouseDown
            // 抢同一次点击，导致刚弹出就被 hideIfVisible 收掉。
            NSPoint point = [NSEvent mouseLocation];
            for (NSArray<NSPanel *> *zones in strongSelf->_zonePanels.allValues) {
                for (NSPanel *zonePanel in zones) {
                    if (NSPointInRect(point, zonePanel.frame)) { return; }
                }
            }
            [strongSelf->_panel hideIfVisible];
        }];
    }

    _localKeyMonitor = [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown handler:^NSEvent *(NSEvent *event) {
        AppDelegate *strongSelf = weakSelf;
        HubPanelController *panel = strongSelf->_panel;
        if (!panel) { return event; }
        // Esc：先退出浏览层，已经在顶层才关面板
        if (event.keyCode == 53) {
            if ([panel isBrowsing]) {
                [panel exitBrowseToWorkspace];
            } else {
                [panel hide];
            }
            return nil;
        }
        // ⌘F：聚焦面板内搜索框
        if ((event.modifierFlags & NSEventModifierFlagCommand) && event.keyCode == 3) {
            [panel focusSearchField];
            return nil;
        }
        // ⌫ / ←：返回上一级
        if (event.keyCode == 51 || (event.keyCode == 123 && [panel isBrowsing])) {
            if ([panel isBrowsing]) {
                [panel goUpOneLevel];
                return nil;
            }
        }
        // 方向键 / 回车：网格键盘导航（搜索框内同样按列表项移动）
        if ([panel handlePanelKeyDown:event]) { return nil; }
        return event;
    }];

    BOOL demoMode = [[[NSProcessInfo processInfo] arguments] containsObject:@"--demo"]
        || [[NSFileManager defaultManager] fileExistsAtPath:@"/tmp/holdergent-demo"];
    BOOL quietMode = [[NSFileManager defaultManager] fileExistsAtPath:@"/tmp/holdergent-quiet"];
    // 只有真开了「滚轴中键呼出」才值得为权限弹窗打扰；快捷键和菜单栏都不需要辅助功能
    if (Store.shared.middleClickEnabled && ![MouseTap isTrusted] && !demoMode && !quietMode) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self promptAccessibility:tapStarted];
        });
    }

    if ([[NSFileManager defaultManager] fileExistsAtPath:@"/tmp/holdergent-hotkey-demo"]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            AppDelegate *strongSelf = weakSelf;
            [strongSelf editHotKey];
        });
    }

    // 截图/联调辅助：/tmp/holdergent-open 存在则启动即呼出；/tmp/holdergent-browse 内容为要进入的目录
    if ([[NSFileManager defaultManager] fileExistsAtPath:@"/tmp/holdergent-open"]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            AppDelegate *strongSelf = weakSelf;
            [strongSelf->_panel show];
            NSString *browse = [NSString stringWithContentsOfFile:@"/tmp/holdergent-browse" encoding:NSUTF8StringEncoding error:NULL];
            browse = [browse stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if (browse.length > 0) {
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    AppDelegate *inner = weakSelf;
                    [inner->_panel springLoadPath:browse];
                });
            }
        });
    }
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender {
    return NO;
}

- (void)setupStatusItem {
    _statusItem = [[NSStatusBar systemStatusBar] statusItemWithLength:NSVariableStatusItemLength];
    NSImage *image = [NSImage imageWithSystemSymbolName:@"circle.grid.2x2.fill" accessibilityDescription:@"HolderGent"];
    image.template = YES;
    _statusItem.button.image = image;
    [self rebuildMenu];
}

- (void)rebuildMenu {
    NSMenu *menu = [[NSMenu alloc] init];

    NSMenuItem *open = [[NSMenuItem alloc] initWithTitle:@"呼出面板" action:@selector(togglePanel:) keyEquivalent:[self storedHotKeyEquivalent]];
    open.keyEquivalentModifierMask = [self storedHotKeyModifierFlags];
    open.target = self;
    [menu addItem:open];

    NSMenuItem *editHotKey = [[NSMenuItem alloc] initWithTitle:@"设置呼出快捷键…" action:@selector(editHotKey) keyEquivalent:@""];
    editHotKey.target = self;
    [menu addItem:editHotKey];

    [menu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *workspaceRoot = [[NSMenuItem alloc] initWithTitle:@"工作空间" action:nil keyEquivalent:@""];
    NSMenu *workspaceMenu = [[NSMenu alloc] init];
    NSArray<NSMutableDictionary *> *workspaces = Store.shared.workspaces;
    for (NSInteger i = 0; i < (NSInteger)workspaces.count; i++) {
        NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:workspaces[i][@"name"] action:@selector(selectWorkspace:) keyEquivalent:@""];
        item.tag = i;
        item.state = (i == Store.shared.currentIndex) ? NSControlStateValueOn : NSControlStateValueOff;
        item.target = self;
        [workspaceMenu addItem:item];
    }
    workspaceRoot.submenu = workspaceMenu;
    [menu addItem:workspaceRoot];

    NSMenuItem *newFolderWorkspace = [[NSMenuItem alloc] initWithTitle:@"用现有文件夹新建分类…" action:@selector(newFolderWorkspaceAction:) keyEquivalent:@""];
    newFolderWorkspace.target = _panel;
    [menu addItem:newFolderWorkspace];

    NSMenuItem *newWorkspace = [[NSMenuItem alloc] initWithTitle:@"新建空分类…" action:@selector(newWorkspaceTapped:) keyEquivalent:@""];
    newWorkspace.target = _panel;
    [menu addItem:newWorkspace];

    NSMenuItem *sizeRoot = [[NSMenuItem alloc] initWithTitle:@"图标大小" action:nil keyEquivalent:@""];
    NSMenu *sizeMenu = [[NSMenu alloc] init];
    NSArray *presets = @[@[@0.8, @"小"], @[@1.0, @"标准"], @[@1.25, @"大"], @[@1.5, @"特大"]];
    for (NSArray *pair in presets) {
        CGFloat value = [pair[0] doubleValue];
        NSMenuItem *entry = [[NSMenuItem alloc] initWithTitle:pair[1] action:@selector(setIconScalePreset:) keyEquivalent:@""];
        entry.tag = (NSInteger)llround(value * 100.0);
        entry.state = (fabs(Store.shared.iconScale - value) < 0.04) ? NSControlStateValueOn : NSControlStateValueOff;
        entry.target = self;
        [sizeMenu addItem:entry];
    }
    sizeRoot.submenu = sizeMenu;
    [menu addItem:sizeRoot];

    NSMenuItem *add = [[NSMenuItem alloc] initWithTitle:@"添加文件或文件夹…" action:@selector(addItems) keyEquivalent:@""];
    add.target = self;
    [menu addItem:add];

    NSMenuItem *refresh = [[NSMenuItem alloc] initWithTitle:@"刷新当前分类" action:@selector(forceRefreshContent) keyEquivalent:@"r"];
    refresh.target = _panel;
    [menu addItem:refresh];

    NSMenuItem *clear = [[NSMenuItem alloc] initWithTitle:@"清空当前工作空间" action:@selector(clearWorkspace) keyEquivalent:@""];
    clear.target = self;
    [menu addItem:clear];

    NSMenuItem *autoSize = [[NSMenuItem alloc] initWithTitle:@"自动适配内容大小" action:@selector(resetPanelSize) keyEquivalent:@""];
    autoSize.target = self;
    [menu addItem:autoSize];

    [menu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *middle = [[NSMenuItem alloc] initWithTitle:@"长按滚轴中键呼出" action:@selector(toggleMiddleClick) keyEquivalent:@""];
    middle.state = Store.shared.middleClickEnabled ? NSControlStateValueOn : NSControlStateValueOff;
    middle.target = self;
    [menu addItem:middle];

    NSMenuItem *handleItem = [[NSMenuItem alloc] initWithTitle:@"左侧把手（拖出抽屉）" action:@selector(toggleLeftHandle) keyEquivalent:@""];
    handleItem.state = Store.shared.leftHandleEnabled ? NSControlStateValueOn : NSControlStateValueOff;
    handleItem.target = self;
    [menu addItem:handleItem];

    NSMenuItem *handleScaleRoot = [[NSMenuItem alloc] initWithTitle:@"角标大小（也可 ⌥ 拖角标）" action:nil keyEquivalent:@""];
    NSMenu *handleScaleMenu = [[NSMenu alloc] init];
    NSArray *handlePresets = @[@[@0.8, @"小"], @[@1.0, @"标准"], @[@1.25, @"大"], @[@1.5, @"特大"]];
    for (NSArray *pair in handlePresets) {
        CGFloat value = [pair[0] doubleValue];
        NSMenuItem *entry = [[NSMenuItem alloc] initWithTitle:pair[1] action:@selector(setHandleScalePreset:) keyEquivalent:@""];
        entry.tag = (NSInteger)llround(value * 100.0);
        entry.state = (fabs(Store.shared.handleScale - value) < 0.06) ? NSControlStateValueOn : NSControlStateValueOff;
        entry.target = self;
        [handleScaleMenu addItem:entry];
    }
    handleScaleRoot.submenu = handleScaleMenu;
    [menu addItem:handleScaleRoot];

    NSMenuItem *activationRoot = [[NSMenuItem alloc] initWithTitle:@"左下角呼出方式（点角标 / 触发角）" action:nil keyEquivalent:@""];
    NSMenu *activationMenu = [[NSMenu alloc] init];
    NSArray *activationModes = @[@[@0, @"点击左下角 L 形角标"], @[@1, @"鼠标滑到左下角（触发角）"]];
    for (NSArray *pair in activationModes) {
        NSInteger mode = [pair[0] integerValue];
        NSMenuItem *entry = [[NSMenuItem alloc] initWithTitle:pair[1] action:@selector(setCornerActivationMode:) keyEquivalent:@""];
        entry.tag = mode;
        entry.state = (Store.shared.cornerActivationMode == mode) ? NSControlStateValueOn : NSControlStateValueOff;
        entry.target = self;
        [activationMenu addItem:entry];
    }
    activationRoot.submenu = activationMenu;
    [menu addItem:activationRoot];

    NSMenuItem *doubleTap = [[NSMenuItem alloc] initWithTitle:@"双击 ⌥ 呼出（无需组合键）" action:@selector(toggleDoubleTapOption) keyEquivalent:@""];
    doubleTap.state = Store.shared.doubleTapOptionEnabled ? NSControlStateValueOn : NSControlStateValueOff;
    doubleTap.target = self;
    [menu addItem:doubleTap];

    NSMenuItem *option = [[NSMenuItem alloc] initWithTitle:@"仅按住 ⌥ 时中键生效" action:@selector(toggleRequiresOption) keyEquivalent:@""];
    option.state = Store.shared.requiresOption ? NSControlStateValueOn : NSControlStateValueOff;
    option.target = self;
    [menu addItem:option];

    [menu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *permission = [[NSMenuItem alloc] initWithTitle:@"辅助功能权限…" action:@selector(openAccessibility) keyEquivalent:@""];
    permission.target = self;
    [menu addItem:permission];

    NSMenuItem *reveal = [[NSMenuItem alloc] initWithTitle:@"打开数据文件位置" action:@selector(revealStore) keyEquivalent:@""];
    reveal.target = self;
    [menu addItem:reveal];

    NSMenuItem *exportBackup = [[NSMenuItem alloc] initWithTitle:@"导出配置备份…" action:@selector(exportStoreBackup:) keyEquivalent:@""];
    exportBackup.target = self;
    [menu addItem:exportBackup];

    NSMenuItem *importBackup = [[NSMenuItem alloc] initWithTitle:@"从备份导入配置…" action:@selector(importStoreBackup:) keyEquivalent:@""];
    importBackup.target = self;
    [menu addItem:importBackup];

    [menu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *quit = [[NSMenuItem alloc] initWithTitle:@"退出 HolderGent" action:@selector(quit) keyEquivalent:@"q"];
    quit.target = self;
    [menu addItem:quit];

    _statusItem.menu = menu;
}

- (void)setupLeftHandle {
    _handlePanels = [NSMutableDictionary dictionary];
    _handleViews = [NSMutableDictionary dictionary];
    _zonePanels = [NSMutableDictionary dictionary];
    _zoneViews = [NSMutableDictionary dictionary];
    [self rebuildLeftHandles];

    // 插拔显示器 / 改分辨率 / 换主屏后，把手跟着新排列重铺
    __weak typeof(self) weakSelf = self;
    _screenObserver = [[NSNotificationCenter defaultCenter] addObserverForName:NSApplicationDidChangeScreenParametersNotification
                                                                      object:nil
                                                                       queue:[NSOperationQueue mainQueue]
                                                                  usingBlock:^(NSNotification *note) {
        AppDelegate *strongSelf = weakSelf;
        if (!strongSelf) { return; }
        [strongSelf->_panel resetLeftAnchorForScreenChange];
        [strongSelf rebuildLeftHandles];
    }];
}

/// 热区比臂宽出的余量（pt）：窄条热区略粗于描边，便于点中
static const CGFloat kHandleHotPad = 4.0;

- (NSRect)handleFrameForScreen:(NSScreen *)screen {
    NSRect frame = screen ? screen.frame : NSMakeRect(0, 0, 1440, 900);
    // L 形角标紧贴所在屏的**物理左下角**（visibleFrame 会被 Dock 预留区顶上去 46pt）
    HubHandleMetrics m = HubHandleMetricsForScale(Store.shared.handleScale);
    return NSMakeRect(NSMinX(frame), NSMinY(frame), m.box, m.box);
}

/// 竖直臂热区：贴左边的窄竖条
- (NSRect)handleVerticalZoneFrameForScreen:(NSScreen *)screen {
    NSRect frame = screen ? screen.frame : NSMakeRect(0, 0, 1440, 900);
    HubHandleMetrics m = HubHandleMetricsForScale(Store.shared.handleScale);
    CGFloat vw = m.thickness + 2.0 * kHandleHotPad;
    return NSMakeRect(NSMinX(frame), NSMinY(frame), vw, m.arm);
}

/// 水平臂热区：贴底部的窄横条
- (NSRect)handleHorizontalZoneFrameForScreen:(NSScreen *)screen {
    NSRect frame = screen ? screen.frame : NSMakeRect(0, 0, 1440, 900);
    HubHandleMetrics m = HubHandleMetricsForScale(Store.shared.handleScale);
    CGFloat hw = m.thickness + 2.0 * kHandleHotPad;
    return NSMakeRect(NSMinX(frame), NSMinY(frame), m.arm, hw);
}

- (NSPanel *)makeHandlePanelWithFrame:(NSRect)frame {
    NSPanel *panel = [[NSPanel alloc] initWithContentRect:frame
                                                styleMask:NSWindowStyleMaskBorderless
                                                  backing:NSBackingStoreBuffered
                                                    defer:NO];
    panel.opaque = NO;
    panel.backgroundColor = NSColor.clearColor;
    panel.hasShadow = NO;
    panel.level = NSStatusWindowLevel;
    panel.hidesOnDeactivate = NO;
    panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces
        | NSWindowCollectionBehaviorFullScreenAuxiliary
        | NSWindowCollectionBehaviorStationary;
    return panel;
}

/// 一块屏一组把手：一个全穿透展示面板（画 L 形）+ 竖 / 横两条窄热区面板（接鼠标）。
/// 窗口矩形只覆盖两条臂，臂外没有窗口，从根上不挡左下角桌面 / Dock 的点击。
- (void)buildLeftHandleForScreen:(NSScreen *)screen {
    __weak typeof(self) weakSelf = self;
    __weak NSScreen *weakScreen = screen;
    HubHandleMetrics metrics = HubHandleMetricsForScale(Store.shared.handleScale);
    BOOL enabled = Store.shared.leftHandleEnabled;
    NSNumber *key = HubScreenKey(screen);

    // 回调接线：热区视图共用同一套呼出 / 拖拽 / 缩放逻辑
    void (^wireActions)(LeftHandleView *) = ^(LeftHandleView *v) {
        v.handleScale = Store.shared.handleScale;
        v.onScaleChange = ^(CGFloat scale) {
            AppDelegate *strongSelf = weakSelf;
            if (strongSelf) { [strongSelf applyHandleScale:scale]; }
        };
        v.onPull = ^(CGFloat progress) {
            AppDelegate *strongSelf = weakSelf;
            if (!strongSelf) { return; }
            if (progress <= 0.001 && !strongSelf->_panel.isLeftDocked) { return; }
            [strongSelf->_panel pinToScreen:weakScreen];
            [strongSelf->_panel setLeftPullProgress:progress];
        };
        v.onTap = ^{
            AppDelegate *strongSelf = weakSelf;
            if (!strongSelf) { return; }
            if (Store.shared.cornerActivationMode == 0) {
                // 点击呼出：从这块屏的左下角浮现；已经开着就收起
                if (strongSelf->_panel.isVisible) { [strongSelf->_panel hidePanel]; }
                else { [strongSelf->_panel showFromBottomLeftCorner:weakScreen]; }
            } else {
                // 触发角模式：点角标仍按原来的方式切换抽屉
                [strongSelf->_panel pinToScreen:weakScreen];
                if (strongSelf->_panel.isLeftDocked) { [strongSelf->_panel retractLeftDrawer]; }
                else { [strongSelf->_panel presentLeftDrawer]; }
            }
        };
        v.onCommit = ^(BOOL open) {
            AppDelegate *strongSelf = weakSelf;
            if (!strongSelf) { return; }
            [strongSelf->_panel pinToScreen:weakScreen];
            if (open) { [strongSelf->_panel presentLeftDrawer]; }
            else { [strongSelf->_panel retractLeftDrawer]; }
        };
        v.isOpenProvider = ^BOOL {
            AppDelegate *strongSelf = weakSelf;
            return strongSelf ? strongSelf->_panel.isLeftDocked : NO;
        };
    };

    // 1) 展示面板：完整 L 形，恒全穿透，只负责绘制与悬停高亮
    NSPanel *displayPanel = [self makeHandlePanelWithFrame:[self handleFrameForScreen:screen]];
    displayPanel.ignoresMouseEvents = YES;
    LeftHandleView *displayView = [[LeftHandleView alloc] initWithFrame:NSMakeRect(0, 0, metrics.box, metrics.box)];
    displayView.handleScale = Store.shared.handleScale;
    displayView.zoneSegment = 0;
    wireActions(displayView);
    displayPanel.contentView = displayView;

    // 2) 竖直臂热区（窄竖条）
    NSPanel *vPanel = [self makeHandlePanelWithFrame:[self handleVerticalZoneFrameForScreen:screen]];
    vPanel.ignoresMouseEvents = !enabled;
    LeftHandleView *vView = [[LeftHandleView alloc] initWithFrame:NSMakeRect(0, 0, NSWidth(vPanel.frame), NSHeight(vPanel.frame))];
    vView.zoneSegment = 1;
    wireActions(vView);
    vView.onHoverChange = ^(BOOL hovered) { [displayView setHoveredForTest:hovered]; };
    vPanel.contentView = vView;

    // 3) 水平臂热区（窄横条）
    NSPanel *hPanel = [self makeHandlePanelWithFrame:[self handleHorizontalZoneFrameForScreen:screen]];
    hPanel.ignoresMouseEvents = !enabled;
    LeftHandleView *hView = [[LeftHandleView alloc] initWithFrame:NSMakeRect(0, 0, NSWidth(hPanel.frame), NSHeight(hPanel.frame))];
    hView.zoneSegment = 2;
    wireActions(hView);
    hView.onHoverChange = ^(BOOL hovered) { [displayView setHoveredForTest:hovered]; };
    hPanel.contentView = hView;

    _handlePanels[key] = @[displayPanel, vPanel, hPanel];
    _handleViews[key] = @[displayView, vView, hView];
    _zonePanels[key] = @[vPanel, hPanel];
    _zoneViews[key] = @[vView, hView];

    if (enabled) {
        [displayPanel orderFrontRegardless];
        [vPanel orderFrontRegardless];
        [hPanel orderFrontRegardless];
    }
}

/// 角标缩放：改 store 后把所有屏的把手面板按新尺寸重排（左下角不动）
- (void)applyHandleScale:(CGFloat)scale {
    CGFloat clamped = MAX(0.7, MIN(1.8, scale));
    if (fabs(clamped - Store.shared.handleScale) < 0.005) { return; }
    Store.shared.handleScale = clamped;
    [Store.shared save];
    HubHandleMetrics m = HubHandleMetricsForScale(clamped);
    for (NSScreen *screen in [NSScreen screens]) {
        NSNumber *key = HubScreenKey(screen);
        NSArray<NSPanel *> *panels = _handlePanels[key];
        NSArray<LeftHandleView *> *views = _handleViews[key];
        if (!panels || !views) { continue; }
        LeftHandleView *displayView = views[0];
        displayView.handleScale = clamped;
        [displayView setFrame:NSMakeRect(0, 0, m.box, m.box)];
        [panels[0] setFrame:[self handleFrameForScreen:screen] display:YES];
        [panels[1] setFrame:[self handleVerticalZoneFrameForScreen:screen] display:YES];
        [panels[2] setFrame:[self handleHorizontalZoneFrameForScreen:screen] display:YES];
        for (LeftHandleView *zv in [views subarrayWithRange:NSMakeRange(1, 2)]) {
            zv.handleScale = clamped;
        }
        [displayView setNeedsDisplay:YES];
    }
}

- (void)setHandleScalePreset:(NSMenuItem *)sender {
    [self applyHandleScale:sender.tag / 100.0];
    [self rebuildMenu];
}

- (void)rebuildLeftHandles {
    if (!_handlePanels) { _handlePanels = [NSMutableDictionary dictionary]; }
    if (!_handleViews) { _handleViews = [NSMutableDictionary dictionary]; }
    if (!_zonePanels) { _zonePanels = [NSMutableDictionary dictionary]; }
    if (!_zoneViews) { _zoneViews = [NSMutableDictionary dictionary]; }
    for (NSArray<NSPanel *> *oldPanels in _handlePanels.allValues) {
        for (NSPanel *old in oldPanels) {
            old.contentView = nil;
            [old orderOut:nil];
        }
    }
    [_handlePanels removeAllObjects];
    [_handleViews removeAllObjects];
    [_zonePanels removeAllObjects];
    [_zoneViews removeAllObjects];

    for (NSScreen *screen in [NSScreen screens]) {
        [self buildLeftHandleForScreen:screen];
    }
}

/// 面板出现时把 L 形角标淡出（它正好压在面板左下角上），收起时再淡回来
- (void)showHandles:(BOOL)visible animated:(BOOL)animated {
    BOOL interactive = visible && Store.shared.leftHandleEnabled;
    for (NSNumber *key in _handlePanels.allKeys) {
        NSArray<NSPanel *> *panels = _handlePanels[key];
        for (NSPanel *handlePanel in panels) {
            if (animated) {
                [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
                    context.duration = 0.12;
                    [(NSWindow *)handlePanel.animator setAlphaValue:(visible ? 1.0 : 0.0)];
                } completionHandler:nil];
            } else {
                handlePanel.alphaValue = (visible ? 1.0 : 0.0);
            }
        }
        // 只有两条窄热区接收鼠标；展示面板恒全穿透
        for (NSPanel *zonePanel in _zonePanels[key]) {
            zonePanel.ignoresMouseEvents = !interactive;
        }
    }
}

- (void)toggleLeftHandle {
    Store.shared.leftHandleEnabled = !Store.shared.leftHandleEnabled;
    [Store.shared save];
    BOOL on = Store.shared.leftHandleEnabled;
    for (NSNumber *key in _handlePanels.allKeys) {
        NSArray<NSPanel *> *panels = _handlePanels[key];
        NSArray<LeftHandleView *> *views = _handleViews[key];
        for (NSPanel *handlePanel in panels) {
            handlePanel.alphaValue = (on ? 1.0 : 0.0);
            if (on) { [handlePanel orderFrontRegardless]; }
        }
        for (LeftHandleView *view in views) { view.hidden = !on; }
        for (NSPanel *zonePanel in _zonePanels[key]) {
            zonePanel.ignoresMouseEvents = !on;
        }
    }
    if (!on) {
        [_panel retractLeftDrawer];
        for (NSArray<NSPanel *> *panels in _handlePanels.allValues) {
            for (NSPanel *handlePanel in panels) { [handlePanel orderOut:nil]; }
        }
    }
    [self rebuildMenu];
}

#pragma mark 左下角触发（触发角）

static const CGFloat kHotCornerSize = 6.0;      // 角内判定范围（pt）
static const CFTimeInterval kHotCornerDwell = 0.18;  // 停留多久才算「到角」

- (void)startHotCornerWatch {
    [_cornerTimer invalidate];
    __weak typeof(self) weakSelf = self;
    // 用轮询而不是全局事件监听：不需要额外权限，也不受「面板不可激活」影响
    _cornerTimer = [NSTimer timerWithTimeInterval:0.08 repeats:YES block:^(NSTimer *timer) {
        [weakSelf checkHotCorner];
        [weakSelf checkHoverDismiss];
    }];
    [[NSRunLoop mainRunLoop] addTimer:_cornerTimer forMode:NSRunLoopCommonModes];
}

/// 鼠标点落在哪块屏的左下角（每块屏各有一个左下角）
- (NSScreen *)screenForBottomLeftCorner:(NSPoint)point {
    for (NSScreen *screen in [NSScreen screens]) {
        NSRect frame = screen.frame;
        if (point.x >= NSMinX(frame) && point.x <= NSMinX(frame) + kHotCornerSize &&
            point.y >= NSMinY(frame) && point.y <= NSMinY(frame) + kHotCornerSize) {
            return screen;
        }
    }
    return nil;
}

- (void)checkHotCorner {
    // 呼出方式二选一：只有选了「触发角」才响应鼠标滑入左下角
    if (Store.shared.cornerActivationMode != 1) {
        _cornerArmed = YES;
        _cornerEnteredAt = 0;
        return;
    }
    NSPoint mouse = [NSEvent mouseLocation];
    NSScreen *corner = [self screenForBottomLeftCorner:mouse];
    // 拖着窗口/文件路过角落不算；离开角落后重新武装，停在角里只弹一次
    if (!corner || [NSEvent pressedMouseButtons] != 0) {
        _cornerArmed = YES;
        _cornerEnteredAt = 0;
        return;
    }
    if (!_cornerArmed) { return; }
    CFTimeInterval now = CACurrentMediaTime();
    if (_cornerEnteredAt <= 0) { _cornerEnteredAt = now; return; }
    if (now - _cornerEnteredAt < kHotCornerDwell) { return; }

    _cornerArmed = NO;
    _cornerEnteredAt = 0;
    HubLog(@"hot corner -> %@", NSStringFromRect(corner.frame));
    [_panel showFromBottomLeftCorner:corner];
}

/// 左右 Control 是否被按住（左 59 / 右 62，Carbon virtual keycode）
static BOOL HGControlKeyHeld(void) {
    BOOL cg = CGEventSourceKeyState(kCGEventSourceStateHIDSystemState, 59)
            || CGEventSourceKeyState(kCGEventSourceStateHIDSystemState, 62);
    BOOL nse = ([NSEvent modifierFlags] & NSEventModifierFlagControl) != 0;
    return cg || nse;
}

/// 鼠标离开面板框自动收起；按住 Control 时锁定不消失
- (void)checkHoverDismiss {
    // 离开即收起只在「触发角」呼出方式下生效；点角标模式维持点外部才关
    if (Store.shared.cornerActivationMode != 1) { return; }
    if (!_panel.isVisible) { return; }
    // 按住 Control：面板保持常驻，不随鼠标离开收起
    if (HGControlKeyHeld()) { return; }
    // 拖拽文件 / 拖抽屉路过框外时不要抢着关
    if ([NSEvent pressedMouseButtons] != 0) { return; }

    NSWindow *win = [_panel panelWindow];
    if (!win) { return; }
    // 10pt 缓冲：鼠标贴边抖动不会立刻判离开
    NSRect frame = NSInsetRect(win.frame, -10.0, -10.0);
    NSPoint mouse = [NSEvent mouseLocation];
    BOOL inside = NSPointInRect(mouse, frame);

    if (inside) {
        _hasEnteredPanel = YES;
        _outsideStreak = 0;
        return;
    }

    CFTimeInterval now = CACurrentMediaTime();

    // 触发角刚弹出，鼠标还在角落、尚未进入面板：给一段移入窗口，
    // 在此之前不算离开；只有超时仍没进框才收起。
    if (!_hasEnteredPanel) {
        if (now - _shownAt < 1.2) { return; }
        HubLog(@"hover leave (never entered) -> hide");
        [_panel hideIfVisible];
        return;
    }

    // 已进过面板：过了宽限期后，连续两次轮询落在框外才收起（滞回防抖）
    if (now < _hoverGraceUntil) { return; }
    _outsideStreak++;
    if (_outsideStreak >= 2) {
        HubLog(@"hover leave -> hide");
        [_panel hideIfVisible];
    }
}

- (void)setCornerActivationMode:(NSMenuItem *)sender {
    NSInteger mode = sender.tag;
    if (mode != 0 && mode != 1) { return; }
    Store.shared.cornerActivationMode = mode;
    Store.shared.hotCornerEnabled = (mode == 1);   // 老字段跟着走，保持 store 自洽
    [Store.shared save];
    _cornerEnteredAt = 0;
    _cornerArmed = YES;
    [self rebuildMenu];
}

- (void)promptAccessibility:(BOOL)tapStarted {
    NSAlert *alert = [[NSAlert alloc] init];
    alert.messageText = tapStarted ? @"中键监听已启动" : @"需要辅助功能权限才能监听滚轴中键";
    alert.informativeText = @"在「系统设置 → 隐私与安全性 → 辅助功能」中勾选 HolderGent，然后重新打开本应用。\n快捷键 ⌥⌘↓ 不需要该权限即可使用。";
    [alert addButtonWithTitle:@"打开系统设置"];
    [alert addButtonWithTitle:@"稍后"];
    [NSApp activateIgnoringOtherApps:YES];
    if ([alert runModal] == NSAlertFirstButtonReturn) {
        [MouseTap requestPermission];
    }
}

- (NSString *)storedHotKeyEquivalent {
    switch (Store.shared.hotKeyCode) {
        case kVK_LeftArrow: return [NSString stringWithFormat:@"%C", (unichar)NSLeftArrowFunctionKey];
        case kVK_RightArrow: return [NSString stringWithFormat:@"%C", (unichar)NSRightArrowFunctionKey];
        case kVK_UpArrow: return [NSString stringWithFormat:@"%C", (unichar)NSUpArrowFunctionKey];
        case kVK_DownArrow: return [NSString stringWithFormat:@"%C", (unichar)NSDownArrowFunctionKey];
        case kVK_Space: return @" ";
        case kVK_Return: return @"\r";
        default: return @"";
    }
}

- (NSEventModifierFlags)storedHotKeyModifierFlags {
    UInt32 modifiers = Store.shared.hotKeyModifiers;
    NSEventModifierFlags flags = 0;
    if (modifiers & cmdKey) { flags |= NSEventModifierFlagCommand; }
    if (modifiers & optionKey) { flags |= NSEventModifierFlagOption; }
    if (modifiers & controlKey) { flags |= NSEventModifierFlagControl; }
    if (modifiers & shiftKey) { flags |= NSEventModifierFlagShift; }
    return flags;
}

- (void)editHotKey {
    [self presentHotKeyEditorWithItem:nil
                          initialCode:Store.shared.hotKeyCode
                          initialMods:Store.shared.hotKeyModifiers
                                title:@"设置呼出快捷键"];
}

- (void)editItemHotKey:(NSDictionary *)item {
    NSString *itemID = item[@"id"];
    if (itemID.length == 0) { return; }
    [self presentHotKeyEditorWithItem:item
                          initialCode:[Store.shared hotKeyCodeForItemID:itemID]
                          initialMods:[Store.shared hotKeyModifiersForItemID:itemID]
                                title:@"绑定条目快捷键"];
}

- (void)presentHotKeyEditorWithItem:(NSDictionary *)item
                        initialCode:(UInt32)code
                        initialMods:(UInt32)mods
                              title:(NSString *)title {
    if (_hotKeyPanel) { return; }

    _hotKeyEditItem = item;
    _hotKeyEditItemID = item[@"id"];
    NSString *editItemID = [_hotKeyEditItemID copy];

    NSPanel *panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 380, 196)
                                                styleMask:NSWindowStyleMaskTitled
                                                  backing:NSBackingStoreBuffered
                                                    defer:NO];
    panel.title = title;
    panel.level = NSFloatingWindowLevel;
    panel.releasedWhenClosed = NO;

    NSView *content = panel.contentView;

    NSTextField *heading = [NSTextField labelWithString:@"按下新的组合键"];
    heading.font = [NSFont systemFontOfSize:12.0 weight:NSFontWeightMedium];
    heading.frame = NSMakeRect(24, 138, 332, 18);
    [content addSubview:heading];

    HotKeyRecorderView *recorder = [[HotKeyRecorderView alloc] initWithFrame:NSMakeRect(24, 74, 332, 54)];
    [recorder setInitialKeyCode:code modifiers:mods];
    [content addSubview:recorder];

    NSString *noteText = item == nil
        ? [NSString stringWithFormat:@"当前：%@　　F 键可单独用，字母需带 ⌃⌥⇧⌘", HubHotKeyDisplayString(code, mods)]
        : @"按下组合键直达打开该条目；字母需带 ⌃⌥⇧⌘";
    NSTextField *note = [NSTextField labelWithString:noteText];
    note.font = [NSFont systemFontOfSize:11.0];
    note.textColor = [NSColor secondaryLabelColor];
    note.frame = NSMakeRect(24, 48, 332, 16);
    [content addSubview:note];

    NSButton *cancel = [NSButton buttonWithTitle:@"取消" target:self action:@selector(cancelHotKeyEdit:)];
    cancel.frame = NSMakeRect(212, 12, 72, 26);
    [content addSubview:cancel];

    NSButton *save = [NSButton buttonWithTitle:@"保存" target:self action:@selector(commitHotKeyEdit:)];
    save.frame = NSMakeRect(292, 12, 64, 26);
    save.keyEquivalent = @"\r";
    [content addSubview:save];

    _hotKeyPanel = panel;
    _hotKeyRecorder = recorder;

    [NSApp activateIgnoringOtherApps:YES];
    [panel center];
    [panel makeKeyAndOrderFront:nil];
    [panel orderFrontRegardless];
    [panel makeFirstResponder:recorder];
    HubLog(@"hotkey dialog key=%d", panel.isKeyWindow);

    NSModalResponse response = [NSApp runModalForWindow:panel];
    [panel orderOut:nil];

    if (response == NSModalResponseOK && recorder.hasCapture) {
        UInt32 newCode = recorder.capturedKeyCode;
        UInt32 newMods = recorder.capturedModifiers;
        if (newCode != 0 && newMods != 0) {
            if (item == nil) {
                Store.shared.hotKeyCode = newCode;
                Store.shared.hotKeyModifiers = newMods;
                [Store.shared save];
                if (![_hotKeys registerOwner:@"__panel__" keyCode:newCode modifiers:newMods trigger:nil]) {
                    [self alertHotKeyOccupied];
                }
            } else {
                __weak typeof(self) weakSelf = self;
                BOOL ok = [_hotKeys registerOwner:editItemID
                                          keyCode:newCode
                                        modifiers:newMods
                                          trigger:^{ [weakSelf openItemWithID:editItemID]; }];
                if (ok) {
                    [Store.shared setItemHotKeyCode:newCode modifiers:newMods itemID:editItemID];
                } else {
                    [self alertHotKeyOccupied];
                }
            }
            [self rebuildMenu];
        }
    }

    _hotKeyPanel = nil;
    _hotKeyRecorder = nil;
    _hotKeyEditItem = nil;
    _hotKeyEditItemID = nil;
}

- (void)registerItemHotKeyBinding:(NSDictionary *)binding {
    NSString *itemID = [binding[@"id"] copy];
    UInt32 code = [binding[@"code"] unsignedIntValue];
    UInt32 mods = [binding[@"modifiers"] unsignedIntValue];
    if (itemID.length == 0 || code == 0 || mods == 0) { return; }
    __weak typeof(self) weakSelf = self;
    [_hotKeys registerOwner:itemID keyCode:code modifiers:mods trigger:^{
        [weakSelf openItemWithID:itemID];
    }];
}

/// 内容刷新后：丢弃已失效的条目绑定，按 Store 现存条目重注册
- (void)resyncItemHotKeys {
    [_hotKeys unregisterItemBindings];
    for (NSDictionary *binding in Store.shared.allHotKeyBoundItems) {
        [self registerItemHotKeyBinding:binding];
    }
}

- (NSDictionary *)findItemWithID:(NSString *)itemID {
    for (NSDictionary *ws in Store.shared.workspaces) {
        NSArray *items = ws[@"items"];
        if (![items isKindOfClass:[NSArray class]]) { continue; }
        for (NSDictionary *item in items) {
            if ([item[@"id"] isEqual:itemID]) { return item; }
        }
    }
    return nil;
}

- (void)openItemWithID:(NSString *)itemID {
    NSDictionary *item = [self findItemWithID:itemID];
    if (!item) { return; }  // 条目已移除：容错不动作，重启后随绑定表自愈
    if (_panel.isVisible) { [_panel hide]; }
    [_panel openItem:item];
}

- (void)alertHotKeyOccupied {
    NSBeep();
    NSAlert *alert = [[NSAlert alloc] init];
    alert.messageText = @"这个组合键被系统或其他应用占用了";
    alert.informativeText = @"换一个组合键试试。";
    [alert runModal];
}

- (void)cancelHotKeyEdit:(id)sender {
    [NSApp stopModalWithCode:NSModalResponseCancel];
}

- (void)commitHotKeyEdit:(id)sender {
    [NSApp stopModalWithCode:NSModalResponseOK];
}

- (void)togglePanel:(id)sender {
    if (_panel.isVisible) { [_panel hide]; } else { [_panel show]; }
}

- (void)selectWorkspace:(NSMenuItem *)sender {
    Store.shared.currentIndex = sender.tag;
    [Store.shared save];
    [_panel refresh];
    [self rebuildMenu];
}

- (void)newWorkspaceFromMenu:(id)sender {
    [_panel newWorkspaceTapped:nil];
}

- (void)setIconScalePreset:(NSMenuItem *)sender {
    Store.shared.iconScale = sender.tag / 100.0;
    [Store.shared save];
    [_panel refresh];
    [self rebuildMenu];
}

- (void)addItems {
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.allowsMultipleSelection = YES;
    panel.canChooseDirectories = YES;
    panel.canChooseFiles = YES;
    panel.resolvesAliases = YES;
    panel.treatsFilePackagesAsDirectories = NO;
    panel.prompt = @"添加";
    panel.directoryURL = [NSURL fileURLWithPath:NSHomeDirectory()];
    // 打开对话框前锁定目标工作空间，避免对话框期间切页或多实例导致写错页
    NSInteger targetIndex = Store.shared.currentIndex;
    BOOL wasVisible = _panel.isVisible;
    // 收起自己的 nonactivating 面板再弹选择器：挂 sheet 在它身上会「点了没反应」
    if (wasVisible) { [_panel hide]; }
    [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
    [NSApp activateIgnoringOtherApps:YES];

    void (^finish)(NSModalResponse) = ^(NSModalResponse result) {
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        if (result == NSModalResponseOK) {
            [Store.shared addURLs:panel.URLs toIndex:targetIndex];
            Store.shared.currentIndex = targetIndex;
            [Store.shared save];
            [_panel refresh];
        }
        if (wasVisible) { [_panel show]; }
    };

    [panel beginWithCompletionHandler:finish];
}

- (void)clearWorkspace {
    [Store.shared clearCurrent];
    [_panel refresh];
}

- (void)resetPanelSize {
    Store.shared.preferredWidth = 0;
    Store.shared.preferredHeight = 0;
    [Store.shared save];
    [_panel refresh];
}

- (void)toggleMiddleClick {
    Store.shared.middleClickEnabled = !Store.shared.middleClickEnabled;
    [Store.shared save];
    [self rebuildMenu];
}

- (void)toggleDoubleTapOption {
    Store.shared.doubleTapOptionEnabled = !Store.shared.doubleTapOptionEnabled;
    [Store.shared save];
    [self rebuildMenu];
}

- (void)toggleRequiresOption {
    Store.shared.requiresOption = !Store.shared.requiresOption;
    [Store.shared save];
    [self rebuildMenu];
}

- (void)openAccessibility {
    [MouseTap requestPermission];
}

- (void)revealStore {
    [Store.shared revealStoreFile];
}

- (void)exportStoreBackup:(id)sender {
    NSSavePanel *panel = [NSSavePanel savePanel];
    panel.allowedContentTypes = @[[UTType typeWithIdentifier:@"public.json"]];
    NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
    fmt.dateFormat = @"yyyyMMdd-HHmm";
    panel.nameFieldStringValue = [NSString stringWithFormat:@"holdergent-backup-%@.json", [fmt stringFromDate:[NSDate date]]];
    panel.message = @"导出 HolderGent 配置备份（分类与条目）";
    if ([panel runModal] != NSModalResponseOK) { return; }
    NSError *error = nil;
    if (![Store.shared exportStoreToURL:panel.URL error:&error]) {
        NSAlert *alert = [[NSAlert alloc] init];
        alert.messageText = @"导出失败";
        alert.informativeText = error.localizedDescription ?: @"无法写入备份文件";
        [alert addButtonWithTitle:@"好"];
        [alert runModal];
    }
}

- (void)importStoreBackup:(id)sender {
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.allowedContentTypes = @[[UTType typeWithIdentifier:@"public.json"]];
    panel.message = @"选择此前导出的 HolderGent 配置备份";
    if ([panel runModal] != NSModalResponseOK) { return; }
    NSAlert *confirm = [[NSAlert alloc] init];
    confirm.messageText = @"导入将覆盖当前分类与条目";
    confirm.informativeText = @"建议先导出当前配置备份，再继续。";
    [confirm addButtonWithTitle:@"导入"];
    [confirm addButtonWithTitle:@"取消"];
    if ([confirm runModal] != NSAlertFirstButtonReturn) { return; }
    NSError *error = nil;
    if ([Store.shared importStoreFromURL:panel.URL error:&error]) {
        [_panel refresh];
    } else {
        NSAlert *alert = [[NSAlert alloc] init];
        alert.messageText = @"导入失败";
        alert.informativeText = error.localizedDescription ?: @"备份文件无效，未改动当前配置";
        [alert addButtonWithTitle:@"好"];
        [alert runModal];
    }
}

- (void)quit {
    [NSApp terminate:nil];
}

@end

