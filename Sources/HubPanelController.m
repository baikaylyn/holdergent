// 由 Sources/HolderGent.m 拆出（期 2，2026-11-25）。逻辑逐行搬运，仅换文件。

#import "HubPanelController.h"
#import "HGCommon.h"
#import "Store.h"
#import "DropEffectView.h"
#import "HubItemView.h"
#import "HubGridView.h"
#import "HubTabButton.h"
#import "WheelPanel.h"


@implementation HubPanelController {
    WheelPanel *_panel;
    DropEffectView *_background;
    NSScrollView *_scroll;
    HubGridView *_grid;
    NSStackView *_tabStack;
    NSButton *_addButton;
    NSTextField *_emptyLabel;
    NSView *_divider;
    NSStackView *_header;
    CALayer *_tintLayer;
    CAShapeLayer *_borderLayer;
    BOOL _hasBeenPositioned;
    NSTimer *_leftTimer;
    BOOL _leftDockMode;
    CGFloat _leftProgress;
    CGFloat _leftTargetX;
    CGFloat _leftBaseY;
    // 抽屉所属屏幕：从哪块屏的把手拉出就贴哪块屏，收起后置空
    __weak NSScreen *_pinnedScreen;
    // 左下角浮现态：改尺寸时钉住左下角，不要按中心缩放
    BOOL _anchoredToCorner;
    CALayer *_glassLayer;
    CAGradientLayer *_topSheen;
    CAGradientLayer *_bottomShade;
    CAGradientLayer *_sweepLayer;
    CAShapeLayer *_rimLayer;
    CAGradientLayer *_rimMask;
    NSTimer *_frameTimer;

    // 面板内浏览
    NSString *_browsePath;
    NSStackView *_pathBar;
    NSButton *_backButton;
    NSTextField *_pathLabel;
    NSButton *_bookmarkButton;

    // 图标大小滑轨
    NSSlider *_sizeSlider;
    NSImageView *_sizeGlyph;
    NSTimer *_sizeCommitTimer;

    // 跟随目录的分类：目录一有增删就自动重排（装 App 后不用重开面板）
    dispatch_source_t _dirWatcher;
    NSString *_watchedDir;
    NSTimer *_watchCoalesceTimer;

    // 用户手动改过窗口几何（尺寸 + 左/下边），之后不再强行居中
    BOOL _manualGeometry;

    // 拖入提示与 spring-load
    NSView *_dropBadge;
    NSTextField *_dropLabel;
    NSTimer *_springTimer;
    NSString *_springPath;
    BOOL _dragging;
}

- (instancetype)init {
    self = [super init];
    if (!self) { return nil; }

    _panel = [[WheelPanel alloc] initWithContentRect:NSMakeRect(0, 0, kPanelWidth, kPanelHeight)
                                           styleMask:(NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel)
                                             backing:NSBackingStoreBuffered
                                               defer:NO];
    _panel.opaque = NO;
    _panel.backgroundColor = NSColor.clearColor;
    _panel.hasShadow = YES;
    _panel.level = NSFloatingWindowLevel;
    _panel.floatingPanel = YES;
    _panel.becomesKeyOnlyIfNeeded = NO;
    _panel.hidesOnDeactivate = NO;
    _panel.movableByWindowBackground = NO;
    _panel.acceptsMouseMovedEvents = YES;
    _panel.animationBehavior = NSWindowAnimationBehaviorNone;
    _panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary | NSWindowCollectionBehaviorIgnoresCycle;

    _background = [[DropEffectView alloc] initWithFrame:NSMakeRect(0, 0, kPanelWidth, kPanelHeight)];
    // 浅色毛玻璃：材质用 popover（NSPopover 就是这套），外观锁 VibrantLight，
    // 否则跟着系统深色模式走，暖灰会被拉回冷黑。
    _background.material = NSVisualEffectMaterialHUDWindow;
    _background.blendingMode = NSVisualEffectBlendingModeBehindWindow;
    _background.state = NSVisualEffectStateActive;
    _background.appearance = [NSAppearance appearanceNamed:NSAppearanceNameVibrantDark];
    _background.maskImage = HubRoundedMask(kPanelRadius);
    _background.wantsLayer = YES;

    _tintLayer = [CALayer layer];
    // 暖灰半透底：让壁纸的色块隐约透上来，但不至于把白色文字吃掉
    _tintLayer.backgroundColor = [HubPageColor() colorWithAlphaComponent:HubGlassTintAlpha()].CGColor;
    [_background.layer addSublayer:_tintLayer];

    // 液态玻璃：顶部高光 / 底部压暗 / 扫光 / 渐隐描边
    _glassLayer = [CALayer layer];
    _glassLayer.cornerRadius = kPanelRadius;
    if ([_glassLayer respondsToSelector:@selector(setCornerCurve:)]) {
        _glassLayer.cornerCurve = kCACornerCurveContinuous;
    }
    _glassLayer.masksToBounds = YES;
    [_background.layer addSublayer:_glassLayer];

    _topSheen = [CAGradientLayer layer];
    // 浅色玻璃的顶部反光要更实，否则整块像塑料片
    _topSheen.colors = @[(id)[NSColor colorWithWhite:1.0 alpha:0.105].CGColor,
                         (id)[NSColor colorWithWhite:1.0 alpha:0.035].CGColor,
                         (id)[NSColor colorWithWhite:1.0 alpha:0.0].CGColor];
    _topSheen.locations = @[@0.0, @0.28, @0.60];
    _topSheen.startPoint = CGPointMake(0.5, 1.0);
    _topSheen.endPoint = CGPointMake(0.5, 0.0);
    [_glassLayer addSublayer:_topSheen];

    _bottomShade = [CAGradientLayer layer];
    _bottomShade.colors = @[(id)[NSColor colorWithWhite:0.0 alpha:0.0].CGColor,
                            (id)[NSColor colorWithWhite:0.0 alpha:0.24].CGColor];
    _bottomShade.locations = @[@0.55, @1.0];
    _bottomShade.startPoint = CGPointMake(0.5, 1.0);
    _bottomShade.endPoint = CGPointMake(0.5, 0.0);
    [_glassLayer addSublayer:_bottomShade];

    _sweepLayer = [CAGradientLayer layer];
    _sweepLayer.colors = @[(id)[NSColor colorWithWhite:1.0 alpha:0.0].CGColor,
                           (id)[NSColor colorWithWhite:1.0 alpha:0.09].CGColor,
                           (id)[NSColor colorWithWhite:1.0 alpha:0.0].CGColor];
    _sweepLayer.locations = @[@0.0, @0.5, @1.0];
    _sweepLayer.startPoint = CGPointMake(0.0, 1.0);
    _sweepLayer.endPoint = CGPointMake(1.0, 0.0);
    _sweepLayer.opacity = 0.0;
    [_glassLayer addSublayer:_sweepLayer];

    // 外框描边：用户不要「白圈」，这里直接不画。
    // 层还留着（布局里会摆 frame），描边色为 nil 等于隐形，以后想加回来只改这一处。
    _rimLayer = [CAShapeLayer layer];
    _rimLayer.fillColor = nil;
    _rimLayer.strokeColor = nil;
    _rimLayer.lineWidth = 0.0;
    [_background.layer addSublayer:_rimLayer];

    _rimMask = [CAGradientLayer layer];
    _rimMask.colors = @[(id)[NSColor whiteColor].CGColor,
                        (id)[NSColor colorWithWhite:1.0 alpha:0.22].CGColor];
    _rimMask.startPoint = CGPointMake(0.5, 1.0);
    _rimMask.endPoint = CGPointMake(0.5, 0.0);
    _rimLayer.mask = _rimMask;
    __weak typeof(self) weakSelf = self;
    _background.onFiles = ^(NSArray<NSURL *> *urls) {
        [weakSelf handleDroppedURLs:urls];
    };
    _background.onDragEnter = ^(NSArray<NSURL *> *urls) {
        [weakSelf dragEnteredWithURLs:urls];
    };
    _background.onDragMove = ^(NSPoint point) {
        [weakSelf dragMovedToPoint:point];
    };
    _background.onDragExit = ^{
        [weakSelf dragEndedFeedback];
    };
    _background.onLiveResize = ^{
        [weakSelf layoutForCurrentSize];
    };
    _background.onResizeFinished = ^(NSSize finalSize) {
        HubPanelController *strongSelf = weakSelf;
        if (!strongSelf) { return; }
        [strongSelf commitManualFrame];
        [strongSelf stripLayerAnimations:strongSelf->_background.layer];
        [strongSelf layoutForCurrentSize];
        [strongSelf->_panel display];
    };
    _panel.contentView = _background;

    _tabStack = [[NSStackView alloc] initWithFrame:NSZeroRect];
    _tabStack.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    _tabStack.spacing = 2.0;
    _tabStack.alignment = NSLayoutAttributeCenterY;
    _tabStack.distribution = NSStackViewDistributionFill;
    [_tabStack setContentHuggingPriority:NSLayoutPriorityRequired - 1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    [_tabStack setContentCompressionResistancePriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];

    NSImage *plus = [NSImage imageWithSystemSymbolName:@"plus" accessibilityDescription:@"新建工作空间"];
    plus = [plus imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:12.0 weight:NSFontWeightSemibold]];
    _addButton = [NSButton buttonWithImage:plus target:self action:@selector(addMenuTapped:)];
    _addButton.bordered = NO;
    _addButton.imagePosition = NSImageOnly;
    _addButton.translatesAutoresizingMaskIntoConstraints = NO;
    [_addButton.widthAnchor constraintEqualToConstant:26.0].active = YES;
    [_addButton.heightAnchor constraintEqualToConstant:26.0].active = YES;
    _addButton.toolTip = @"新建分类：可以直接拿现有文件夹当分类";
    _addButton.wantsLayer = YES;
    _addButton.layer.cornerRadius = 13.0;
    if ([_addButton.layer respondsToSelector:@selector(setCornerCurve:)]) {
        _addButton.layer.cornerCurve = kCACornerCurveContinuous;
    }
    _addButton.layer.backgroundColor = HubCardColor().CGColor;
    _addButton.layer.borderWidth = 1.0;
    _addButton.layer.borderColor = HubCardStroke().CGColor;
    // 玻璃上是浅外观，模板图标默认会被染成深色，这里强制白色
    if ([_addButton respondsToSelector:@selector(setContentTintColor:)]) {
        _addButton.contentTintColor = HubTextPrimary();
    }

    // 图标大小滑轨：左侧小方格提示「这是缩放」，右侧无数字，避免和窗口宽度抢空间
    NSImage *gridGlyph = [NSImage imageWithSystemSymbolName:@"square.grid.3x3.fill" accessibilityDescription:@"图标大小"];
    gridGlyph = [gridGlyph imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:11.0 weight:NSFontWeightMedium]];
    _sizeGlyph = [[NSImageView alloc] initWithFrame:NSZeroRect];
    _sizeGlyph.image = gridGlyph;
    _sizeGlyph.contentTintColor = HubTextSecondary();
    _sizeGlyph.translatesAutoresizingMaskIntoConstraints = NO;
    [_sizeGlyph.widthAnchor constraintEqualToConstant:14.0].active = YES;
    [_sizeGlyph.heightAnchor constraintEqualToConstant:14.0].active = YES;
    _sizeGlyph.toolTip = @"图标大小";

    _sizeSlider = [NSSlider sliderWithValue:HubIconScale() minValue:0.65 maxValue:1.6 target:self action:@selector(sizeSliderChanged:)];
    _sizeSlider.controlSize = NSControlSizeSmall;
    _sizeSlider.translatesAutoresizingMaskIntoConstraints = NO;
    [_sizeSlider.widthAnchor constraintEqualToConstant:78.0].active = YES;
    _sizeSlider.toolTip = @"拖动调整图标大小（0.65×–1.6×）";
    _sizeSlider.continuous = YES;
    if ([_sizeSlider respondsToSelector:@selector(setTrackFillColor:)]) {
        _sizeSlider.trackFillColor = HubAccentTeal();
    }

    NSView *spacer = [[NSView alloc] initWithFrame:NSZeroRect];
    [spacer setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];

    _header = [NSStackView stackViewWithViews:@[_tabStack, _addButton, spacer, _sizeGlyph, _sizeSlider]];
    _header.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    _header.spacing = 10.0;
    _header.alignment = NSLayoutAttributeCenterY;
    _header.distribution = NSStackViewDistributionFill;
    _header.edgeInsets = NSEdgeInsetsMake(0, 0, 0, 2);
    // 头部靠手写 frame 定位：必须关掉「由约束决定尺寸」，否则整条会塌成内容宽度、滑轨挤到中间
    _header.translatesAutoresizingMaskIntoConstraints = YES;
    _header.autoresizingMask = NSViewNotSizable;
    [_background addSubview:_header];

    // 浏览态路径条：返回 / 路径 / 收藏，只在进入文件夹后出现
    _backButton = [NSButton buttonWithImage:[self chevronImage] target:self action:@selector(backTapped:)];
    _backButton.bordered = NO;
    _backButton.imagePosition = NSImageOnly;
    _backButton.translatesAutoresizingMaskIntoConstraints = NO;
    [_backButton.widthAnchor constraintEqualToConstant:22.0].active = YES;
    [_backButton.heightAnchor constraintEqualToConstant:22.0].active = YES;
    _backButton.toolTip = @"返回上一级（⌫）";

    _pathLabel = [NSTextField labelWithString:@""];
    _pathLabel.font = [NSFont systemFontOfSize:11.5 weight:NSFontWeightMedium];
    _pathLabel.textColor = HubTextSecondary();
    _pathLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
    [_pathLabel setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    [_pathLabel setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];

    _bookmarkButton = [NSButton buttonWithImage:[self starImage] target:self action:@selector(bookmarkTapped:)];
    _bookmarkButton.bordered = NO;
    _bookmarkButton.imagePosition = NSImageOnly;
    _bookmarkButton.translatesAutoresizingMaskIntoConstraints = NO;
    [_bookmarkButton.widthAnchor constraintEqualToConstant:22.0].active = YES;
    [_bookmarkButton.heightAnchor constraintEqualToConstant:22.0].active = YES;
    _bookmarkButton.toolTip = @"把当前文件夹加入工作空间";

    _pathBar = [NSStackView stackViewWithViews:@[_backButton, _pathLabel, _bookmarkButton]];
    _pathBar.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    _pathBar.spacing = 8.0;
    _pathBar.alignment = NSLayoutAttributeCenterY;
    _pathBar.distribution = NSStackViewDistributionFill;
    _pathBar.hidden = YES;
    [_background addSubview:_pathBar];

    _divider = [[NSView alloc] initWithFrame:NSZeroRect];
    _divider.wantsLayer = YES;
    _divider.layer.backgroundColor = [NSColor colorWithWhite:1.0 alpha:0.07].CGColor;
    [_background addSubview:_divider];

    _scroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    _scroll.drawsBackground = NO;
    _scroll.hasVerticalScroller = YES;
    _scroll.hasHorizontalScroller = NO;
    _scroll.horizontalScrollElasticity = NSScrollElasticityNone;
    _scroll.autohidesScrollers = YES;
    _scroll.borderType = NSNoBorder;
    _grid = [[HubGridView alloc] initWithFrame:NSMakeRect(0, 0, kPanelWidth - 16, kPanelHeight)];
    _grid.controller = self;
    _scroll.documentView = _grid;
    _scroll.scrollerStyle = NSScrollerStyleOverlay;
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(scrollBoundsChanged:)
                                                 name:NSViewBoundsDidChangeNotification
                                               object:_scroll.contentView];
    [_background addSubview:_scroll];

    _emptyLabel = [NSTextField labelWithString:@"把文件或文件夹拖进来，或点右上角 + 添加"];
    _emptyLabel.font = [NSFont systemFontOfSize:12.0];
    _emptyLabel.textColor = HubTextSecondary();
    _emptyLabel.alignment = NSTextAlignmentCenter;
    _emptyLabel.hidden = YES;
    [_background addSubview:_emptyLabel];

    // 拖入提示条：告诉用户这一下会「加引用 / 复制 / 移动」到哪里
    _dropBadge = [[NSView alloc] initWithFrame:NSZeroRect];
    _dropBadge.wantsLayer = YES;
    _dropBadge.layer.cornerRadius = 13.0;
    if ([_dropBadge.layer respondsToSelector:@selector(setCornerCurve:)]) {
        _dropBadge.layer.cornerCurve = kCACornerCurveContinuous;
    }
    // 浅色玻璃上白色文字需要一块压暗的底，否则提示条会「白字压白雾」看不见
    _dropBadge.layer.backgroundColor = [NSColor colorWithWhite:1.0 alpha:0.14].CGColor;
    _dropBadge.layer.borderWidth = 1.0;
    _dropBadge.layer.borderColor = HubAccentTeal().CGColor;
    _dropBadge.hidden = YES;

    _dropLabel = [NSTextField labelWithString:@""];
    _dropLabel.font = [NSFont systemFontOfSize:11.5 weight:NSFontWeightMedium];
    _dropLabel.textColor = HubTextPrimary();
    _dropLabel.alignment = NSTextAlignmentCenter;
    [_dropBadge addSubview:_dropLabel];
    [_background addSubview:_dropBadge];

    _borderLayer = [CAShapeLayer layer];
    _borderLayer.fillColor = nil;
    _borderLayer.strokeColor = nil;   // 同样不画外描边
    _borderLayer.lineWidth = 0.0;
    [_background.layer addSublayer:_borderLayer];

    [self refresh];
    return self;
}

- (NSWindow *)panelWindow {
    return _panel;
}

- (BOOL)isVisible {
    return _panel.isVisible;
}

- (void)refresh {
    if (_panel.isVisible) {
        [self transitionToNewContent];
        return;
    }
    [self reloadContentSync];
    [self updatePanelSize];
    [self layoutForCurrentSize];
    if (!_hasBeenPositioned) {
        [self centerPanelAnimated:NO];
        _hasBeenPositioned = YES;
    } else {
        [self clampPanelIntoVisibleFrame];
    }
    _scroll.alphaValue = 1.0;
}

/// 标签页 + 路径条 + 网格一次性重建（供 refresh / 过渡 / 改图标大小共用）
- (void)reloadContentSync {
    [self rebuildTabs];
    [self updatePathBar];
    _grid.items = [self currentDisplayItems];
    [self refreshDirectoryWatcher];
}

/// 切换工作空间 / 内容变化：先淡出，再把窗口尺寸和位置平滑过渡到新内容，最后阶梯淡入
- (void)transitionToNewContent {
    HubLog(@"transition begin index=%ld items=%lu", (long)Store.shared.currentIndex, (unsigned long)_grid.items.count);
    [_frameTimer invalidate];
    _frameTimer = nil;

    __weak typeof(self) weakSelf = self;
    NSView *scroll = _scroll;
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
        context.duration = 0.10;
        context.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseIn];
        [(NSView *)scroll.animator setAlphaValue:0.0];
    } completionHandler:^{
        HubPanelController *strongSelf = weakSelf;
        if (!strongSelf) { return; }
        [strongSelf reloadContentSync];
        [strongSelf animateToContentSize];
    }];
}

- (void)animateToContentSize {
    // 窗口尺寸一帧到位：动画窗口 frame 会让系统阴影和内容跟不上，
    // 所以用「瞬时改尺寸 + 轻微缩放入场」掩盖跳变，视觉上更跟手。
    NSSize targetSize = [self targetSizeForCurrentContent];
    NSRect currentFrame = _panel.frame;
    NSRect endFrame;
    if (_leftDockMode) {
        if (!_manualGeometry) {
            NSRect visible = [self screenForPanel].visibleFrame;
            _leftBaseY = NSMidY(visible) - targetSize.height / 2.0;
        }
        endFrame = NSMakeRect(_leftTargetX, _leftBaseY, targetSize.width, targetSize.height);
    } else {
        endFrame = NSMakeRect(NSMidX(currentFrame) - targetSize.width / 2.0,
                              NSMidY(currentFrame) - targetSize.height / 2.0,
                              targetSize.width,
                              targetSize.height);
    }
    HubLog(@"resize to %@ from %@", NSStringFromRect(endFrame), NSStringFromRect(currentFrame));
    [_panel setFrame:endFrame display:YES];
    [self layoutForCurrentSize];

    CABasicAnimation *pop = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
    pop.fromValue = @0.985;
    pop.toValue = @1.0;
    pop.duration = 0.2;
    pop.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
    [_background.layer addAnimation:pop forKey:@"contentPop"];

    [self finishContentTransition];
}

- (void)finishContentTransition {
    HubLog(@"finish transition size=%@", NSStringFromSize(_panel.frame.size));
    _scroll.alphaValue = 0.0;
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
        context.duration = 0.14;
        context.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
        [(NSView *)_scroll.animator setAlphaValue:1.0];
    } completionHandler:nil];
    [self animateItemsIn];
}

- (NSRect)centeredFrameForSize:(NSSize)size {
    NSScreen *screen = [self screenForPanel];
    NSRect visible = screen ? screen.visibleFrame : NSMakeRect(0, 0, 1440, 900);
    return NSMakeRect(NSMidX(visible) - size.width / 2.0,
                      NSMidY(visible) - size.height / 2.0,
                      size.width,
                      size.height);
}

- (void)rebuildTabs {
    for (NSView *view in [_tabStack.arrangedSubviews copy]) {
        [_tabStack removeArrangedSubview:view];
        [view removeFromSuperview];
    }
    NSArray<NSMutableDictionary *> *workspaces = Store.shared.workspaces;
    NSInteger current = MIN(MAX(0, Store.shared.currentIndex), (NSInteger)workspaces.count - 1);
    for (NSInteger i = 0; i < (NSInteger)workspaces.count; i++) {
        HubTabButton *tab = [[HubTabButton alloc] initWithTitle:workspaces[i][@"name"]
                                                            tag:i
                                                         target:self
                                                         action:@selector(tabTapped:)];
        tab.selectedTab = (i == current);
        // 工作空间多起来时让标签自己让位，而不是把右侧滑轨挤出去
        [tab setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
        tab.menu = [self tabContextMenuForIndex:i];
        [_tabStack addArrangedSubview:tab];
    }
}

- (NSMenu *)tabContextMenuForIndex:(NSInteger)index {
    NSMenu *menu = [[NSMenu alloc] init];

    NSMenuItem *rename = [[NSMenuItem alloc] initWithTitle:@"重命名…" action:@selector(renameWorkspaceFromMenu:) keyEquivalent:@""];
    rename.tag = index;
    rename.target = self;
    [menu addItem:rename];

    NSMenuItem *add = [[NSMenuItem alloc] initWithTitle:@"添加文件到此处…" action:@selector(addFilesToWorkspaceFromMenu:) keyEquivalent:@""];
    add.tag = index;
    add.target = self;
    [menu addItem:add];

    NSString *folder = nil;
    if (index >= 0 && index < (NSInteger)Store.shared.workspaces.count) {
        NSString *candidate = Store.shared.workspaces[index][@"folder"];
        if ([candidate isKindOfClass:[NSString class]] && candidate.length > 0) { folder = candidate; }
    }
    if (folder) {
        NSMenuItem *reveal = [[NSMenuItem alloc] initWithTitle:@"在访达中显示这个文件夹" action:@selector(revealWorkspaceFolderFromMenu:) keyEquivalent:@""];
        reveal.tag = index;
        reveal.target = self;
        [menu addItem:reveal];
    }

    [menu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *remove = [[NSMenuItem alloc] initWithTitle:@"删除这个分类" action:@selector(deleteWorkspaceFromMenu:) keyEquivalent:@""];
    remove.tag = index;
    remove.target = self;
    remove.enabled = (Store.shared.workspaces.count > 1);
    [menu addItem:remove];

    return menu;
}

- (void)revealWorkspaceFolderFromMenu:(NSMenuItem *)sender {
    NSInteger index = sender.tag;
    if (index < 0 || index >= (NSInteger)Store.shared.workspaces.count) { return; }
    NSString *folder = Store.shared.workspaces[index][@"folder"];
    if (![folder isKindOfClass:[NSString class]] || folder.length == 0) { return; }
    [[NSWorkspace sharedWorkspace] activateFileViewerSelectingURLs:@[[NSURL fileURLWithPath:folder]]];
    [self hide];
}

- (void)refreshContent {
    [self refresh];
}

/// 强制重读当前目录并重排：目录监听偶发漏事件时（例如 App 在别的卷上装好）用手动兜底
- (void)forceRefreshContent {
    [self reloadContentSync];
    [self layoutForCurrentSize];
    _emptyLabel.hidden = (_grid.items.count > 0);
    if (_panel.isVisible) {
        if (!_manualGeometry) { [self updatePanelSize]; }
        [self animateItemsIn];
    }
    HubLog(@"force refresh: %lu items", (unsigned long)_grid.items.count);
}

- (void)scrollBoundsChanged:(NSNotification *)notification {
    [_grid clearHover];
}

- (NSSize)targetSizeForCurrentContent {
    CGFloat sideMargin = 20.0;
    CGFloat topMargin = 18.0;
    CGFloat headerHeight = 30.0;
    CGFloat headerGap = 10.0;
    CGFloat dividerHeight = 1.0;
    CGFloat contentGap = 8.0;
    CGFloat bottomMargin = 16.0;
    BOOL browsing = [self isBrowsing];
    CGFloat pathChrome = browsing ? (kPathBarHeight + kPathBarGap) : 0.0;
    CGFloat chrome = topMargin + headerHeight + headerGap + pathChrome + dividerHeight + contentGap + bottomMargin;

    CGFloat width = Store.shared.preferredWidth;
    if (width <= 0) {
        CGFloat maxWidth = HubMaxPanelWidth();
        NSInteger count = MAX(1, (NSInteger)_grid.items.count);
        CGFloat ideal = kGridPadding * 2.0 + count * (HubItemWidth() + kGridSpacing) - kGridSpacing + 6.0;
        CGFloat maxContent = maxWidth - sideMargin * 2.0;
        width = MAX(kMinPanelWidth, MIN(maxWidth, sideMargin * 2.0 + MIN(ideal, maxContent)));
    }

    CGFloat height = Store.shared.preferredHeight;
    if (height <= 0) {
        _scroll.frame = NSMakeRect(sideMargin, bottomMargin, MAX(10.0, width - sideMargin * 2.0), 140.0);
        [_grid reflowWithWidth:_scroll.contentSize.width];
        CGFloat oneRow = kGridPadding * 2.0 + HubItemHeight();
        height = chrome + MAX(oneRow, _grid.frame.size.height);
    }

    NSScreen *screen = [self screenForPanel];
    CGFloat maxHeight = screen ? NSHeight(screen.visibleFrame) - 80.0 : kPanelHeight;
    return NSMakeSize(MAX(460.0, width), MAX(240.0, MIN(height, maxHeight)));
}

- (void)commitManualFrame {
    NSRect frame = _panel.frame;
    Store.shared.preferredWidth = frame.size.width;
    Store.shared.preferredHeight = frame.size.height;
    [Store.shared save];
    _manualGeometry = YES;
    _anchoredToCorner = NO;
    if (_leftDockMode) {
        _leftTargetX = NSMinX(frame);
        _leftBaseY = NSMinY(frame);
    }
    HubLog(@"manual frame %@", NSStringFromRect(frame));
}

- (void)stripLayerAnimations:(CALayer *)layer {
    if (!layer) { return; }
    [layer removeAllAnimations];
    for (CALayer *child in layer.sublayers) {
        [self stripLayerAnimations:child];
    }
}

- (void)updatePanelSize {
    NSSize size = [self targetSizeForCurrentContent];
    NSRect frame = _panel.frame;
    if (!NSEqualSizes(frame.size, size)) {
        if (_anchoredToCorner) {
            // 左下角浮现态：左下角钉住，只往上/右长
            frame.size = size;
            NSScreen *screen = [self screenForPanel];
            if (screen) {
                NSRect visible = screen.visibleFrame;
                if (NSMaxY(frame) > NSMaxY(visible) - 8.0) {
                    frame.origin.y = MAX(NSMinY(visible) + 8.0, NSMaxY(visible) - 8.0 - size.height);
                }
            }
        } else {
            NSPoint center = NSMakePoint(NSMidX(frame), NSMidY(frame));
            frame.size = size;
            frame.origin = NSMakePoint(center.x - size.width / 2.0, center.y - size.height / 2.0);
        }
        [_panel setFrame:frame display:NO];
    }
}

- (void)layoutForCurrentSize {
    // 拖边缘改尺寸时这里每个事件都跑一次。CALayer 默认吃 0.25s 隐式动画，
    // 不加这个事务，深色底/玻璃层会落后窗口一大截，顶部露出一条没上色的横带。
    [CATransaction begin];
    [CATransaction setDisableActions:YES];

    NSSize size = _panel.frame.size;
    CGFloat w = size.width;
    CGFloat h = size.height;
    CGFloat sideMargin = 20.0;
    CGFloat topMargin = 18.0;
    CGFloat headerHeight = 30.0;
    CGFloat headerGap = 10.0;
    CGFloat dividerHeight = 1.0;
    CGFloat contentGap = 8.0;
    CGFloat bottomMargin = 16.0;
    CGFloat innerWidth = MAX(10.0, w - sideMargin * 2.0);
    BOOL browsing = [self isBrowsing];

    _background.frame = NSMakeRect(0, 0, w, h);
    _tintLayer.frame = _background.bounds;

    _header.frame = NSMakeRect(sideMargin, h - topMargin - headerHeight, innerWidth, headerHeight);
    CGFloat cursorY = h - topMargin - headerHeight - headerGap;
    if (browsing) {
        _pathBar.hidden = NO;
        _pathBar.frame = NSMakeRect(sideMargin, cursorY - kPathBarHeight, innerWidth - 4.0, kPathBarHeight);
        cursorY -= (kPathBarHeight + kPathBarGap);
    } else {
        _pathBar.hidden = YES;
    }
    CGFloat dividerY = cursorY;
    _divider.frame = NSMakeRect(sideMargin, dividerY, innerWidth, dividerHeight);

    _scroll.frame = NSMakeRect(sideMargin, bottomMargin, innerWidth, MAX(10.0, dividerY - contentGap - bottomMargin));
    [_grid reflowWithWidth:_scroll.contentSize.width];
    if (_scroll.contentView.bounds.origin.x != 0.0) {
        [_scroll.contentView setBoundsOrigin:NSMakePoint(0.0, _scroll.contentView.bounds.origin.y)];
    }

    _emptyLabel.stringValue = browsing ? @"这个文件夹是空的" : @"把文件或文件夹拖进来，或点上方 + 新建分类";
    _emptyLabel.frame = NSMakeRect(sideMargin, NSMidY(_scroll.frame) - 10.0, innerWidth, 20.0);
    _emptyLabel.hidden = (_grid.items.count > 0);

    // 拖入提示条：贴底居中
    if (!_dropBadge.hidden) {
        NSSize textSize = [_dropLabel.stringValue sizeWithAttributes:@{ NSFontAttributeName: _dropLabel.font }];
        CGFloat badgeWidth = MIN(innerWidth - 8.0, textSize.width + 26.0);
        CGFloat badgeHeight = 24.0;
        _dropBadge.frame = NSMakeRect(round(NSMidX(_scroll.frame) - badgeWidth / 2.0),
                                      bottomMargin + 10.0,
                                      badgeWidth,
                                      badgeHeight);
        _dropLabel.frame = NSMakeRect(6.0, 4.0, badgeWidth - 12.0, badgeHeight - 8.0);
    }

    _borderLayer.frame = _background.bounds;
    CGFloat radius = kPanelRadius - 0.5;
    CGRect outlineRect = NSRectToCGRect(NSInsetRect(_background.bounds, 0.5, 0.5));
    CGPathRef outline = CGPathCreateWithRoundedRect(outlineRect, radius, radius, NULL);
    _borderLayer.path = outline;
    CGPathRelease(outline);

    _glassLayer.frame = _background.bounds;
    _topSheen.frame = CGRectMake(0, h * 0.52, w, h * 0.48);
    _bottomShade.frame = CGRectMake(0, 0, w, h * 0.34);
    _sweepLayer.frame = _background.bounds;
    _rimLayer.frame = _background.bounds;
    _rimMask.frame = _rimLayer.bounds;

    CGRect rimRect = NSRectToCGRect(NSInsetRect(_background.bounds, 0.75, 0.75));
    CGPathRef rimPath = CGPathCreateWithRoundedRect(rimRect, kPanelRadius - 0.75, kPanelRadius - 0.75, NULL);
    _rimLayer.path = rimPath;
    CGPathRelease(rimPath);

    [CATransaction commit];

    [_panel invalidateCursorRectsForView:_background];
}

- (NSScreen *)screenForPanel {
    // 抽屉已经属于某块屏（多屏各有一个把手）时，别再跟着鼠标满屏跑
    if (_leftDockMode && _pinnedScreen && [[NSScreen screens] containsObject:_pinnedScreen]) {
        return _pinnedScreen;
    }
    NSPoint mouse = [NSEvent mouseLocation];
    for (NSScreen *candidate in [NSScreen screens]) {
        if (NSMouseInRect(mouse, candidate.frame, NO)) { return candidate; }
    }
    return [NSScreen mainScreen] ?: [NSScreen screens].firstObject;
}

- (void)pinToScreen:(NSScreen *)screen {
    // 抽屉已经拉开时又去拉另一块屏的把手：锚点当场搬家，别让抽屉留在旧屏
    if (screen && _leftDockMode && screen != _pinnedScreen) {
        _pinnedScreen = screen;
        NSRect visible = [self screenForPanel].visibleFrame;
        NSSize size = _panel.frame.size;
        _leftTargetX = NSMinX(visible) + 18.0;
        _leftBaseY = NSMidY(visible) - size.height / 2.0;
        [self applyLeftFrame];
        return;
    }
    _pinnedScreen = screen;
}

- (void)resetLeftAnchorForScreenChange {
    [_leftTimer invalidate];
    _leftTimer = nil;
    if (_leftDockMode || _panel.isVisible) {
        _leftDockMode = NO;
        _leftProgress = 0.0;
        [_panel orderOut:nil];
    }
    _pinnedScreen = nil;
    _hasBeenPositioned = NO;
    if (self.onPresentationChange) { self.onPresentationChange(NO); }
}

#pragma mark 左侧把手抽屉

- (void)beginLeftPresentation {
    HubLog(@"beginLeftPresentation %@", [NSThread callStackSymbols][1]);
    [self refresh];
    _leftDockMode = YES;
    _leftProgress = 0.0;

    NSSize size = _panel.frame.size;
    HubLog(@"left begin size=%@ visible=%@", NSStringFromSize(size), NSStringFromRect([self screenForPanel].visibleFrame));
    NSRect visible = [self screenForPanel].visibleFrame;
    // 小条在屏幕左下角，药丸右缘在 8pt；面板左缘再留 10pt 呼吸位。
    // 抽屉竖直方向跟着小条走（底边对齐），别从屏幕正中窜出来
    _leftTargetX = NSMinX(visible) + 18.0;
    CGFloat baseY = NSMinY(visible) + 12.0;
    baseY = MIN(baseY, NSMaxY(visible) - size.height - 12.0);
    _leftBaseY = MAX(NSMinY(visible) + 12.0, baseY);
    _manualGeometry = NO;
    _anchoredToCorner = NO;

    [_panel setFrame:NSMakeRect(_leftTargetX - size.width, _leftBaseY, size.width, size.height) display:NO];
    _panel.alphaValue = 1.0;
    [_panel orderFrontRegardless];
    [self layoutForCurrentSize];
    // 抽屉一露头就把角标淡出：它正好压在面板左下角
    if (self.onPresentationChange) { self.onPresentationChange(YES); }
    // 抽屉一露头就把角标淡出：它正好压在面板左下角
    if (self.onPresentationChange) { self.onPresentationChange(YES); }
}

- (void)applyLeftFrame {
    NSSize size = _panel.frame.size;
    CGFloat x = _leftTargetX - size.width * (1.0 - _leftProgress);
    [_panel setFrame:NSMakeRect(x, _leftBaseY, size.width, size.height) display:NO];
}

- (void)setLeftPullProgress:(CGFloat)progress {
    if (!_leftDockMode) { [self beginLeftPresentation]; }
    _leftProgress = MAX(0.0, MIN(1.0, progress));
    [self applyLeftFrame];
}

- (BOOL)isLeftDocked {
    return _leftDockMode;
}

- (void)animateLeftToProgress:(CGFloat)target duration:(NSTimeInterval)duration {
    [_leftTimer invalidate];
    _leftTimer = nil;

    if (!_leftDockMode) { [self beginLeftPresentation]; }

    CGFloat start = _leftProgress;
    NSTimeInterval startTime = CACurrentMediaTime();
    __weak typeof(self) weakSelf = self;
    _leftTimer = [NSTimer timerWithTimeInterval:(1.0 / 60.0) repeats:YES block:^(NSTimer *timer) {
        HubPanelController *strongSelf = weakSelf;
        if (!strongSelf) { [timer invalidate]; return; }
        double progress = MIN(1.0, (CACurrentMediaTime() - startTime) / MAX(0.01, duration));
        double eased = 1.0 - pow(1.0 - progress, 3.0);
        strongSelf->_leftProgress = start + (target - start) * eased;
        [strongSelf applyLeftFrame];
        if (progress >= 1.0) {
            [timer invalidate];
            strongSelf->_leftTimer = nil;
            HubLog(@"left anim end target=%.2f frame=%@", target, NSStringFromRect(strongSelf->_panel.frame));
            if (target <= 0.001) {
                strongSelf->_leftDockMode = NO;
                strongSelf->_pinnedScreen = nil;
                [strongSelf->_panel orderOut:nil];
                if (strongSelf.onPresentationChange) { strongSelf.onPresentationChange(NO); }
                [strongSelf->_panel setFrameOrigin:NSMakePoint(strongSelf->_leftTargetX, strongSelf->_leftBaseY)];
            }
        }
    }];
    [[NSRunLoop mainRunLoop] addTimer:_leftTimer forMode:NSRunLoopCommonModes];
}

- (void)presentLeftDrawer {
    HubLog(@"presentLeftDrawer");
    if (!_leftDockMode || _leftProgress < 0.99) {
        if (!_leftDockMode) { [self beginLeftPresentation]; }
        [self animateLeftToProgress:1.0 duration:0.26];
    }
}

- (void)retractLeftDrawer {
    HubLog(@"retractLeftDrawer");
    if (!_leftDockMode) { return; }
    [self animateLeftToProgress:0.0 duration:0.2];
}

/// 保证窗口至少有一部分留在屏幕内（缩放/切页后）
- (void)clampPanelIntoVisibleFrame {
    if (_leftDockMode) { [self applyLeftFrame]; return; }
    NSScreen *screen = [self screenForPanel];
    if (!screen) { return; }
    NSRect visible = screen.visibleFrame;
    NSRect frame = _panel.frame;
    CGFloat margin = 40.0;
    if (NSMaxX(frame) < NSMinX(visible) + margin) { frame.origin.x = NSMinX(visible) + margin * 2.0 - frame.size.width; }
    if (NSMinX(frame) > NSMaxX(visible) - margin) { frame.origin.x = NSMaxX(visible) - margin; }
    if (NSMinY(frame) > NSMaxY(visible) - 60.0) { frame.origin.y = NSMaxY(visible) - 60.0 - frame.size.height; }
    if (NSMaxY(frame) < NSMinY(visible) + 60.0) { frame.origin.y = NSMinY(visible) + 60.0; }
    if (!NSEqualRects(frame, _panel.frame)) {
        [_panel setFrame:frame display:NO];
    }
}

- (void)centerPanelAnimated:(BOOL)animated {
    if (_leftDockMode) { [self applyLeftFrame]; return; }
    NSRect target = [self centeredFrameForSize:_panel.frame.size];
    if (NSEqualRects(_panel.frame, target)) { return; }

    if (animated && _panel.isVisible) {
        NSWindow *panel = _panel;
        [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
            context.duration = 0.18;
            context.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
            [(NSWindow *)panel.animator setFrame:target display:YES];
        } completionHandler:nil];
    } else {
        [_panel setFrame:target display:YES];
    }
}

- (void)show {
    HubLog(@"show begin frame=%@", NSStringFromRect(_panel.frame));
    if (_leftDockMode) {
        [_leftTimer invalidate];
        _leftTimer = nil;
        _leftDockMode = NO;
        _leftProgress = 0.0;
    }
    // 快捷键/中键呼出：抽屉跟着鼠标所在的屏，不沿用上次把手的归属
    _pinnedScreen = nil;
    _anchoredToCorner = NO;
    // 每次呼出都回到工作空间顶层，避免上次浏览的目录让人以为丢了分类
    _browsePath = nil;
    [self refresh];
    [_background.layer removeAllAnimations];
    [_tintLayer removeAllAnimations];

    // 左侧小条存在时，面板从小条处拉出并紧贴它；关掉小条才用居中弹窗
    BOOL docked = Store.shared.leftHandleEnabled;
    if (docked) {
        [self beginLeftPresentation];
        [self animateLeftToProgress:1.0 duration:0.24];
    } else {
        _panel.alphaValue = 0.0;
        if (!_hasBeenPositioned) {
            [self centerPanelAnimated:NO];
            _hasBeenPositioned = YES;
        } else {
            [self clampPanelIntoVisibleFrame];
        }
        [_panel makeKeyAndOrderFront:nil];
        [_panel orderFrontRegardless];

        NSWindow *panel = _panel;
        [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
            context.duration = 0.16;
            context.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
            [(NSWindow *)panel.animator setAlphaValue:1.0];
        } completionHandler:nil];
    }

    CATransform3D start = CATransform3DConcat(CATransform3DMakeScale(0.94, 0.94, 1.0),
                                              CATransform3DMakeTranslation(0.0, -14.0, 0.0));
    CASpringAnimation *spring = [CASpringAnimation animationWithKeyPath:@"transform"];
    spring.fromValue = [NSValue valueWithCATransform3D:start];
    spring.toValue = [NSValue valueWithCATransform3D:CATransform3DIdentity];
    spring.mass = 1.0;
    spring.stiffness = 300.0;
    spring.damping = 22.0;
    spring.initialVelocity = 0.0;
    spring.duration = spring.settlingDuration;
    [_background.layer addAnimation:spring forKey:@"panelIn"];

    if (self.onPresentationChange) { self.onPresentationChange(YES); }
    [self playGlassSweep];
    [self animateItemsIn];
}

/// 出场时一道斜向高光扫过玻璃表面
- (void)playGlassSweep {
    _sweepLayer.opacity = 1.0;
    CAKeyframeAnimation *sweep = [CAKeyframeAnimation animationWithKeyPath:@"locations"];
    sweep.values = @[@[@(-0.75), @(-0.4), @0.0],
                     @[@0.4, @0.75, @1.1],
                     @[@1.0, @1.4, @1.8]];
    sweep.keyTimes = @[@0.0, @0.5, @1.0];
    sweep.duration = 0.9;
    sweep.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    [_sweepLayer addAnimation:sweep forKey:@"glassSweep"];

    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.9 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        HubPanelController *strongSelf = weakSelf;
        if (!strongSelf) { return; }
        [CATransaction begin];
        [CATransaction setAnimationDuration:0.2];
        strongSelf->_sweepLayer.opacity = 0.0;
        [CATransaction commit];
    });
}

- (void)animateItemsIn {
    NSArray<NSView *> *views = _grid.subviews;
    NSTimeInterval step = MIN(0.018, 0.18 / MAX(1.0, (double)views.count));
    for (NSInteger i = 0; i < (NSInteger)views.count; i++) {
        NSView *view = views[i];
        if (![view isKindOfClass:[HubItemView class]]) { continue; }
        [(HubItemView *)view animateInWithDelay:(0.04 + step * (NSTimeInterval)i)];
    }
}

- (void)hide {
    HubLog(@"hide called visible=%d", _panel.isVisible);
    [self stopDirectoryWatcher];
    if (_leftDockMode) { [self retractLeftDrawer]; return; }
    if (!_panel.isVisible) { return; }

    [_frameTimer invalidate];
    _frameTimer = nil;

    CABasicAnimation *shrink = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
    shrink.fromValue = @1.0;
    shrink.toValue = @0.985;
    shrink.duration = 0.12;
    shrink.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseIn];
    [_background.layer addAnimation:shrink forKey:@"panelOut"];

    NSWindow *panel = _panel;
    __weak typeof(self) weakSelf = self;
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
        context.duration = 0.12;
        context.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseIn];
        [(NSWindow *)panel.animator setAlphaValue:0.0];
    } completionHandler:^{
        HubPanelController *strongSelf = weakSelf;
        if (!strongSelf || !strongSelf->_panel.isVisible) { return; }
        [strongSelf->_panel orderOut:nil];
        strongSelf->_panel.alphaValue = 1.0;
        strongSelf->_scroll.alphaValue = 1.0;
        [strongSelf->_background.layer removeAllAnimations];
        if (strongSelf.onPresentationChange) { strongSelf.onPresentationChange(NO); }
    }];
}

- (void)hideIfVisible {
    if (_panel.isVisible) { [self hide]; }
}

- (void)hidePanel {
    [self hide];
}

#pragma mark 左下角浮现

/// 从屏幕左下角「长」出来：锚定左下角做缩放 + 淡入，配合玻璃扫光
- (void)showFromBottomLeftCorner:(NSScreen *)screen {
    HubLog(@"corner show screen=%@", screen ? NSStringFromRect(screen.frame) : @"nil");
    if (!screen) { [self show]; return; }
    if (_panel.isVisible) { return; }   // 已经开着就不打断

    [_leftTimer invalidate];
    _leftTimer = nil;
    _leftDockMode = NO;
    _leftProgress = 0.0;
    _pinnedScreen = nil;
    _anchoredToCorner = YES;
    _browsePath = nil;
    [self refresh];
    [_background.layer removeAllAnimations];
    [_tintLayer removeAllAnimations];
    [self stripLayerAnimations:_background.layer];

    NSRect visible = screen.visibleFrame;
    NSSize size = [self targetSizeForCurrentContent];
    CGFloat inset = 14.0;
    CGFloat x = NSMinX(visible) + inset;
    CGFloat y = NSMinY(visible) + inset;
    if (y + size.height > NSMaxY(visible) - inset) {
        y = MAX(NSMinY(visible) + inset, NSMaxY(visible) - inset - size.height);
    }
    [_panel setFrame:NSMakeRect(x, y, size.width, size.height) display:NO];
    _hasBeenPositioned = YES;
    _panel.alphaValue = 1.0;
    [_scroll setAlphaValue:1.0];
    [_panel orderFrontRegardless];
    [self layoutForCurrentSize];

    if (self.onPresentationChange) { self.onPresentationChange(YES); }
    [self animateCornerPop];
    [self playGlassSweep];
    [self animateItemsIn];
}

/// 左下角为不动点做缩放：center 锚点下要补 (1-s)*size/2 的位移
- (void)animateCornerPop {
    CALayer *layer = _background.layer;
    CGSize size = _background.bounds.size;
    NSArray<NSNumber *> *scales = @[@0.10, @0.46, @0.80, @1.0];
    NSMutableArray *values = [NSMutableArray array];
    for (NSNumber *number in scales) {
        CGFloat s = number.doubleValue;
        CATransform3D scale = CATransform3DMakeScale(s, s, 1.0);
        CATransform3D move = CATransform3DMakeTranslation((1.0 - s) * size.width / 2.0,
                                                          (1.0 - s) * size.height / 2.0, 0.0);
        [values addObject:[NSValue valueWithCATransform3D:CATransform3DConcat(move, scale)]];
    }
    CAKeyframeAnimation *pop = [CAKeyframeAnimation animationWithKeyPath:@"transform"];
    pop.values = values;
    pop.keyTimes = @[@0.0, @0.40, @0.75, @1.0];
    pop.duration = 0.38;
    pop.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
    [layer addAnimation:pop forKey:@"cornerPop"];

    CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
    fade.fromValue = @0.0;
    fade.toValue = @1.0;
    fade.duration = 0.20;
    fade.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
    [layer addAnimation:fade forKey:@"cornerFade"];
}

- (void)tabTapped:(HubTabButton *)sender {
    HubLog(@"tab tapped %ld", (long)sender.tag);
    NSInteger index = sender.tag;
    if (index < 0 || index == Store.shared.currentIndex) { return; }
    Store.shared.currentIndex = index;
    [Store.shared save];
    if (self.onWorkspaceChange) { self.onWorkspaceChange(index); }
    [self refresh];
}

- (void)addTapped:(id)sender {
    if (self.onAddRequest) { self.onAddRequest(); }
}

#pragma mark 内容来源（工作空间层 / 目录浏览层）

- (BOOL)isBrowsing {
    return _browsePath.length > 0;
}

- (NSString *)browsePath {
    return _browsePath;
}

/// 当前真正在展示的目录：浏览层优先；没有浏览层时，若这个分类绑定了文件夹就用它
- (NSString *)effectiveDirectory {
    if ([self isBrowsing]) { return _browsePath; }
    NSString *folder = Store.shared.currentWorkspace[@"folder"];
    if ([folder isKindOfClass:[NSString class]] && folder.length > 0) { return folder; }
    return nil;
}

#pragma mark 跟随目录的实时刷新

/// 给当前展示的目录挂一个 vnode 监听：装/删 App 后网格自己更新，不用重开面板
- (void)refreshDirectoryWatcher {
    NSString *dir = [self effectiveDirectory];
    if (_dirWatcher && ((dir.length == 0 && _watchedDir.length == 0) || [dir isEqualToString:_watchedDir])) { return; }
    [self stopDirectoryWatcher];
    if (dir.length == 0) { return; }

    int fd = open(dir.fileSystemRepresentation, O_EVTONLY);
    if (fd < 0) { return; }
    dispatch_source_t source = dispatch_source_create(DISPATCH_SOURCE_TYPE_VNODE,
                                                     (uintptr_t)fd,
                                                     DISPATCH_VNODE_WRITE | DISPATCH_VNODE_DELETE | DISPATCH_VNODE_RENAME | DISPATCH_VNODE_EXTEND,
                                                     dispatch_get_main_queue());
    if (!source) { close(fd); return; }

    __weak typeof(self) weakSelf = self;
    dispatch_source_set_event_handler(source, ^{
        [weakSelf watchedDirectoryDidChange];
    });
    dispatch_source_set_cancel_handler(source, ^{
        close(fd);
    });
    dispatch_resume(source);
    _dirWatcher = source;
    _watchedDir = [dir copy];
}

- (void)stopDirectoryWatcher {
    [_watchCoalesceTimer invalidate];
    _watchCoalesceTimer = nil;
    if (_dirWatcher) {
        dispatch_source_cancel(_dirWatcher);
        _dirWatcher = nil;
    }
    _watchedDir = nil;
}

/// 一次安装/拷贝会连着触发好几个 vnode 事件，攒 0.3s 再刷新
- (void)watchedDirectoryDidChange {
    if (_watchCoalesceTimer) { return; }
    __weak typeof(self) weakSelf = self;
    _watchCoalesceTimer = [NSTimer scheduledTimerWithTimeInterval:0.3 repeats:NO block:^(NSTimer *timer) {
        [weakSelf reloadWatchedDirectory];
    }];
}

- (void)reloadWatchedDirectory {
    _watchCoalesceTimer = nil;
    if (!_panel.isVisible) { return; }
    NSArray<NSDictionary *> *items = [self currentDisplayItems];
    NSMutableArray *before = [NSMutableArray array];
    for (NSDictionary *item in _grid.items) { [before addObject:item[@"id"] ?: @""]; }
    NSMutableArray *after = [NSMutableArray array];
    for (NSDictionary *item in items) { [after addObject:item[@"id"] ?: @""]; }
    if ([before isEqualToArray:after]) { return; }

    HubLog(@"watched directory changed: %lu -> %lu items",
           (unsigned long)before.count, (unsigned long)after.count);
    _grid.items = items;
    [self layoutForCurrentSize];
    if (!_manualGeometry) { [self updatePanelSize]; }
    _emptyLabel.hidden = (items.count > 0);
    [self animateItemsIn];
}

/// 顶层返回工作空间条目（或绑定文件夹的内容）；浏览态返回目录内容
- (NSArray<NSDictionary *> *)currentDisplayItems {
    NSString *directory = [self effectiveDirectory];
    if (directory) {
        return [self itemsInDirectory:directory];
    }

    NSMutableArray *result = [NSMutableArray array];
    for (NSDictionary *item in Store.shared.currentItems) {
        NSString *path = item[@"path"];
        if (![path isKindOfClass:[NSString class]] || path.length == 0) { continue; }
        BOOL exists = [[NSFileManager defaultManager] fileExistsAtPath:path];
        [result addObject:@{
            @"id": item[@"id"] ?: path,
            @"path": path,
            @"mode": @"workspace",
            @"isDir": @(HubPathIsBrowsableDirectory(path)),
            @"missing": @(!exists)
        }];
    }
    return result;
}

- (NSArray<NSDictionary *> *)itemsInDirectory:(NSString *)directory {
    NSFileManager *fileManager = [NSFileManager defaultManager];
    NSArray<NSString *> *names = [fileManager contentsOfDirectoryAtPath:directory error:NULL];
    if (![names isKindOfClass:[NSArray class]]) { return @[]; }

    NSMutableArray<NSString *> *folders = [NSMutableArray array];
    NSMutableArray<NSString *> *files = [NSMutableArray array];
    for (NSString *name in names) {
        if (name.length == 0 || [name hasPrefix:@"."]) { continue; }
        NSString *full = [directory stringByAppendingPathComponent:name];
        if (HubPathIsBrowsableDirectory(full)) { [folders addObject:full]; }
        else { [files addObject:full]; }
    }
    [folders sortUsingSelector:@selector(localizedStandardCompare:)];
    [files sortUsingSelector:@selector(localizedStandardCompare:)];

    NSMutableArray *result = [NSMutableArray array];
    for (NSString *path in folders) {
        [result addObject:@{ @"id": path, @"path": path, @"mode": @"browse", @"isDir": @YES, @"missing": @NO }];
    }
    for (NSString *path in files) {
        [result addObject:@{ @"id": path, @"path": path, @"mode": @"browse", @"isDir": @NO, @"missing": @NO }];
    }
    // 极端目录（几万项）只展示前 3000 个，避免一次性建几千个视图卡住面板
    if (result.count > 3000) { [result removeObjectsInRange:NSMakeRange(3000, result.count - 3000)]; }
    return result;
}

- (void)updatePathBar {
    BOOL browsing = [self isBrowsing];
    _pathBar.hidden = !browsing;
    if (browsing) {
        _pathLabel.stringValue = HubDisplayPath(_browsePath);
        _backButton.toolTip = @"返回上一级（⌫）";
    }
}

/// 分类绑定的文件夹（有才是文件夹型分类）
- (NSString *)workspaceRootFolder {
    NSString *folder = Store.shared.currentWorkspace[@"folder"];
    if ([folder isKindOfClass:[NSString class]] && folder.length > 0) { return folder; }
    return nil;
}

- (void)applyContentChange {
    if (_panel.isVisible) {
        [self transitionToNewContent];
    } else {
        [self refresh];
    }
}

- (void)enterDirectory:(NSString *)path {
    if (!HubPathIsBrowsableDirectory(path)) { return; }
    // 进到的正是这个分类自己的根目录时，等于回到顶层
    NSString *root = [self workspaceRootFolder];
    if (root.length > 0 && [path isEqualToString:root]) {
        _browsePath = nil;
        [self applyContentChange];
        return;
    }
    _browsePath = [path copy];
    HubLog(@"enter %@", _browsePath);
    [self applyContentChange];
}

- (void)exitBrowseToWorkspace {
    if (![self isBrowsing]) { return; }
    _browsePath = nil;
    [self applyContentChange];
}

- (void)goUpOneLevel {
    if (![self isBrowsing]) { return; }
    NSString *parent = [_browsePath stringByDeletingLastPathComponent];
    NSString *root = [self workspaceRootFolder];
    if (parent.length == 0 || [parent isEqualToString:_browsePath]) {
        [self exitBrowseToWorkspace];
        return;
    }
    if (root.length > 0 && [parent isEqualToString:root]) {
        _browsePath = nil;
        [self applyContentChange];
        return;
    }
    [self enterDirectory:parent];
}

- (NSImage *)chevronImage {
    NSImage *image = [NSImage imageWithSystemSymbolName:@"chevron.left" accessibilityDescription:@"返回"];
    image = [image imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:11.0 weight:NSFontWeightSemibold]];
    return image;
}

- (NSImage *)starImage {
    NSImage *image = [NSImage imageWithSystemSymbolName:@"plus.square.on.square" accessibilityDescription:@"加入工作空间"];
    image = [image imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:11.0 weight:NSFontWeightSemibold]];
    return image;
}

#pragma mark HubPanelActions

- (void)openItem:(NSDictionary *)item {
    NSString *path = item[@"path"];
    if (![path isKindOfClass:[NSString class]] || path.length == 0) { return; }

    if (HubPathIsBrowsableDirectory(path)) {
        [self enterDirectory:path];
        return;
    }

    NSURL *url = [NSURL fileURLWithPath:path];
    if (![[NSFileManager defaultManager] fileExistsAtPath:path]) {
        NSBeep();
        return;
    }
    [[NSWorkspace sharedWorkspace] openURL:url];
    [self hide];
}

- (void)springLoadPath:(NSString *)path {
    if (path.length == 0) { return; }
    [self enterDirectory:path];
}

- (void)cancelSpringLoad {
    [_springTimer invalidate];
    _springTimer = nil;
    _springPath = nil;
    [_grid clearHover];
}

#pragma mark 工作空间增删

- (void)newWorkspaceTapped:(id)sender {
    NSString *name = [self promptNameWithTitle:@"新建空分类" defaultName:@"新分类" hint:@"建好后可以把文件或文件夹拖进去。"];
    if (name.length == 0) { return; }
    [Store.shared addWorkspaceNamed:name];
    _browsePath = nil;
    if (self.onWorkspaceChange) { self.onWorkspaceChange(Store.shared.currentIndex); }
    [self refresh];
}

#pragma mark 新建分类菜单

- (void)addMenuTapped:(NSButton *)sender {
    NSMenu *menu = [self addMenu];
    [menu popUpMenuPositioningItem:nil
                        atLocation:NSMakePoint(0, NSHeight(sender.bounds) + 6.0)
                            inView:sender];
}

- (NSMenu *)addMenu {
    NSMenu *menu = [[NSMenu alloc] init];

    NSMenuItem *folder = [[NSMenuItem alloc] initWithTitle:@"用现有文件夹新建分类…"
                                                    action:@selector(newFolderWorkspaceAction:)
                                             keyEquivalent:@""];
    folder.target = self;
    [menu addItem:folder];

    NSMenuItem *empty = [[NSMenuItem alloc] initWithTitle:@"新建空分类…"
                                                   action:@selector(newWorkspaceTapped:)
                                            keyEquivalent:@""];
    empty.target = self;
    [menu addItem:empty];

    [menu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *files = [[NSMenuItem alloc] initWithTitle:@"添加文件或文件夹到当前分类…"
                                                   action:@selector(addFilesAction:)
                                            keyEquivalent:@""];
    files.target = self;
    [menu addItem:files];

    return menu;
}

/// 选一个现有文件夹 → 直接变成一个分类标签，网格展示它的内容
- (void)newFolderWorkspaceAction:(id)sender {
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.canChooseDirectories = YES;
    panel.canChooseFiles = NO;
    panel.allowsMultipleSelection = NO;
    panel.resolvesAliases = YES;
    panel.prompt = @"作为分类";
    panel.message = @"选一个文件夹，它里面的东西会直接显示在这个分类里";
    panel.directoryURL = [NSURL fileURLWithPath:NSHomeDirectory()];

    // 面板是 nonactivating panel，挂 sheet 会「点了没反应」；
    // 先收起自己的面板，把激活策略临时切回 Regular，用独立窗口形式弹选择器
    BOOL wasVisible = _panel.isVisible;
    if (wasVisible) { [self hide]; }
    [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
    [NSApp activateIgnoringOtherApps:YES];

    __weak typeof(self) weakSelf = self;
    [panel beginWithCompletionHandler:^(NSModalResponse result) {
        HubPanelController *strongSelf = weakSelf;
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        if (!strongSelf) { return; }
        if (result == NSModalResponseOK && panel.URLs.count > 0) {
            NSString *path = panel.URLs.firstObject.URLByStandardizingPath.path;
            [Store.shared addWorkspaceWithFolder:path];
            strongSelf->_browsePath = nil;
            if (strongSelf.onWorkspaceChange) { strongSelf.onWorkspaceChange(Store.shared.currentIndex); }
            [strongSelf refresh];
            [strongSelf show];
            return;
        }
        if (wasVisible) { [strongSelf show]; }
    }];
}

- (void)addFilesAction:(id)sender {
    if (self.onAddRequest) { self.onAddRequest(); }
}

- (void)renameWorkspaceFromMenu:(NSMenuItem *)sender {
    NSInteger index = sender.tag;
    if (index < 0 || index >= (NSInteger)Store.shared.workspaces.count) { return; }
    NSString *currentName = Store.shared.workspaces[index][@"name"] ?: @"";
    NSString *name = [self promptNameWithTitle:@"重命名工作空间" defaultName:currentName hint:@"只改显示名，不影响里面的条目。"];
    if (name.length == 0) { return; }
    [Store.shared renameWorkspaceAtIndex:index toName:name];
    if (self.onWorkspaceChange) { self.onWorkspaceChange(Store.shared.currentIndex); }
    [self refresh];
}

- (void)addFilesToWorkspaceFromMenu:(NSMenuItem *)sender {
    NSInteger index = sender.tag;
    if (index >= 0 && index < (NSInteger)Store.shared.workspaces.count) {
        Store.shared.currentIndex = index;
        [Store.shared save];
    }
    if (self.onAddRequest) { self.onAddRequest(); }
}

- (void)deleteWorkspaceFromMenu:(NSMenuItem *)sender {
    NSInteger index = sender.tag;
    if (index < 0 || index >= (NSInteger)Store.shared.workspaces.count) { return; }
    if (Store.shared.workspaces.count <= 1) {
        NSBeep();
        return;
    }
    NSString *name = Store.shared.workspaces[index][@"name"] ?: @"";
    NSAlert *alert = [[NSAlert alloc] init];
    alert.messageText = [NSString stringWithFormat:@"删除工作空间「%@」？", name];
    alert.informativeText = @"只删除这个分类里的快捷方式，磁盘上的文件不受影响。";
    [alert addButtonWithTitle:@"删除"];
    [alert addButtonWithTitle:@"取消"];
    [NSApp activateIgnoringOtherApps:YES];
    if ([alert runModal] != NSAlertFirstButtonReturn) { return; }

    if ([Store.shared removeWorkspaceAtIndex:index]) {
        _browsePath = nil;
        if (self.onWorkspaceChange) { self.onWorkspaceChange(Store.shared.currentIndex); }
        [self refresh];
    }
}

/// 模态输入名字；取消或空名字返回 nil
- (NSString *)promptNameWithTitle:(NSString *)title defaultName:(NSString *)defaultName hint:(NSString *)hint {
    NSAlert *alert = [[NSAlert alloc] init];
    alert.messageText = title;
    alert.informativeText = hint ?: @"";
    [alert addButtonWithTitle:@"确定"];
    [alert addButtonWithTitle:@"取消"];

    NSTextField *field = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 240, 24)];
    field.stringValue = defaultName ?: @"";
    field.font = [NSFont systemFontOfSize:13.0];
    alert.accessoryView = field;

    [NSApp activateIgnoringOtherApps:YES];
    [alert.window makeFirstResponder:field];
    NSModalResponse response = [alert runModal];
    if (response != NSAlertFirstButtonReturn) { return nil; }

    NSString *name = [field.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return name.length > 0 ? name : nil;
}

#pragma mark 图标大小滑轨

- (void)sizeSliderChanged:(NSSlider *)sender {
    Store.shared.iconScale = sender.doubleValue;
    if (_panel.isVisible) {
        // 只重排现有格子：重建视图会重新取 43 个图标，改窗口尺寸会让头部从光标下跑掉，
        // 两者都会让滑轨「拖不动 / 一跳一跳」，所以这里两样都不做。
        [_grid reflowWithWidth:_scroll.contentSize.width];
        if (_scroll.contentView.bounds.origin.y > _grid.frame.size.height) {
            [_scroll.contentView scrollToPoint:NSMakePoint(0.0, 0.0)];
            [_scroll reflectScrolledClipView:_scroll.contentView];
        }
        [self scheduleSizeCommit];
    } else {
        [self refresh];
    }
    [self scheduleStoreSave];
}

/// 松手约 0.45s 后，再让面板长到能装下当前图标
- (void)scheduleSizeCommit {
    [_sizeCommitTimer invalidate];
    _sizeCommitTimer = [NSTimer scheduledTimerWithTimeInterval:0.45 repeats:NO block:^(NSTimer *timer) {
        HubPanelController *strongSelf = self;
        if (!strongSelf) { return; }
        if (!strongSelf->_panel.isVisible) { [strongSelf refresh]; return; }
        [strongSelf animateToContentSize];
    }];
}

- (void)scheduleStoreSave {
    [_frameTimer invalidate];
    _frameTimer = [NSTimer scheduledTimerWithTimeInterval:0.4 repeats:NO block:^(NSTimer *timer) {
        [Store.shared save];
    }];
}

#pragma mark 路径条

- (void)backTapped:(id)sender {
    BOOL option = ([NSEvent modifierFlags] & NSEventModifierFlagOption) != 0;
    if (option) { [self exitBrowseToWorkspace]; }
    else { [self goUpOneLevel]; }
}

- (void)bookmarkTapped:(id)sender {
    if (![self isBrowsing]) { return; }
    [Store.shared addURLs:@[[NSURL fileURLWithPath:_browsePath]] toIndex:Store.shared.currentIndex];
    [self refresh];
    [self flashBadgeText:[NSString stringWithFormat:@"已加入「%@」", Store.shared.currentWorkspace[@"name"] ?: @"工作空间"]];
}

#pragma mark 拖入

- (void)dragEnteredWithURLs:(NSArray<NSURL *> *)urls {
    _dragging = YES;
    [self updateDropBadgeToTarget:nil];
}

- (void)dragMovedToPoint:(NSPoint)point {
    if (!_dragging) { return; }

    // 拖到顶部标签栏：提示「松手 = 用这个文件夹建分类」
    if (NSPointInRect(point, _header.frame)) {
        [self cancelSpringLoadTimerOnly];
        [_grid clearHover];
        [self updateDropBadgeForTabCreation];
        return;
    }

    // 面板坐标 → 网格坐标（网格在 scrollview 里，且有滚动偏移）
    NSPoint inGrid = [_grid convertPoint:point fromView:_background];
    HubItemView *hit = [_grid highlightDropTargetAtPoint:inGrid];

    if (hit && hit.isBrowsable) {
        [self updateDropBadgeToTarget:hit.item[@"path"]];
        [self scheduleSpringLoadForPath:hit.item[@"path"]];
        return;
    }
    [self cancelSpringLoadTimerOnly];
    [self updateDropBadgeToTarget:nil];
}

- (void)updateDropBadgeForTabCreation {
    _dropLabel.stringValue = @"松手 = 用这个文件夹新建分类";
    _dropBadge.hidden = NO;
    [self layoutForCurrentSize];
    if (_dropBadge.alphaValue < 0.99) {
        _dropBadge.alphaValue = 0.0;
        [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
            context.duration = 0.12;
            [(NSView *)self->_dropBadge.animator setAlphaValue:1.0];
        } completionHandler:nil];
    }
}

- (void)scheduleSpringLoadForPath:(NSString *)path {
    if ([_springPath isEqualToString:path]) { return; }
    [_springTimer invalidate];
    _springTimer = nil;
    _springPath = [path copy];
    __weak typeof(self) weakSelf = self;
    _springTimer = [NSTimer scheduledTimerWithTimeInterval:0.45 repeats:NO block:^(NSTimer *timer) {
        HubPanelController *strongSelf = weakSelf;
        if (!strongSelf || !strongSelf->_dragging) { return; }
        NSString *target = strongSelf->_springPath;
        [strongSelf cancelSpringLoadTimerOnly];
        if (HubPathIsBrowsableDirectory(target)) { [strongSelf enterDirectory:target]; }
    }];
}

- (void)cancelSpringLoadTimerOnly {
    [_springTimer invalidate];
    _springTimer = nil;
    _springPath = nil;
}

- (void)dragEndedFeedback {
    _dragging = NO;
    [self cancelSpringLoadTimerOnly];
    [_grid clearHover];
    _dropBadge.hidden = YES;
}

/// 文案随「层 + 修饰键」变：让用户落下前就知道会发生什么
- (void)updateDropBadgeToTarget:(NSString *)targetPath {
    NSUInteger flags = [NSEvent modifierFlags];
    BOOL optionDown = (flags & NSEventModifierFlagOption) != 0;
    BOOL commandDown = (flags & NSEventModifierFlagCommand) != 0;

    NSString *text = nil;
    if (targetPath.length > 0) {
        text = [NSString stringWithFormat:@"放进「%@」", targetPath.lastPathComponent];
    } else if ([self effectiveDirectory]) {
        NSString *dirName = [self effectiveDirectory].lastPathComponent ?: [self effectiveDirectory];
        if (optionDown) { text = [NSString stringWithFormat:@"仅加入分类（不复制到「%@」）", dirName]; }
        else if (commandDown) { text = [NSString stringWithFormat:@"移动到「%@」", dirName]; }
        else { text = [NSString stringWithFormat:@"复制到「%@」 · ⌘ 移动 · ⌥ 只加引用", dirName]; }
    } else {
        NSString *spaceName = Store.shared.currentWorkspace[@"name"] ?: @"分类";
        text = [NSString stringWithFormat:@"加入「%@」", spaceName];
    }

    _dropLabel.stringValue = text;
    _dropBadge.hidden = NO;
    [self layoutForCurrentSize];

    // 淡入一次即可，拖动过程中反复重排会抖
    if (_dropBadge.alphaValue < 0.99) {
        _dropBadge.alphaValue = 0.0;
        [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
            context.duration = 0.12;
            [(NSView *)self->_dropBadge.animator setAlphaValue:1.0];
        } completionHandler:nil];
    }
}

- (void)flashBadgeText:(NSString *)text {
    _dropLabel.stringValue = text ?: @"";
    _dropBadge.hidden = NO;
    _dropBadge.alphaValue = 1.0;
    [self layoutForCurrentSize];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
            context.duration = 0.25;
            [(NSView *)self->_dropBadge.animator setAlphaValue:0.0];
        } completionHandler:^{
            self->_dropBadge.hidden = YES;
            self->_dropBadge.alphaValue = 1.0;
        }];
    });
}

- (void)handleDroppedURLs:(NSArray<NSURL *> *)urls {
    NSUInteger flags = [NSEvent modifierFlags];
    BOOL optionDown = (flags & NSEventModifierFlagOption) != 0;
    BOOL commandDown = (flags & NSEventModifierFlagCommand) != 0;

    // 落点是否压在某个文件夹格子上
    NSPoint windowPoint = [_background.window convertPointFromScreen:[NSEvent mouseLocation]];
    NSPoint inPanel = [_background convertPoint:windowPoint fromView:nil];

    // 落在标签栏上：单个文件夹 → 直接新建一个文件夹型分类
    if (NSPointInRect(inPanel, _header.frame) && urls.count == 1) {
        NSString *path = urls.firstObject.URLByStandardizingPath.path;
        if (HubPathIsBrowsableDirectory(path)) {
            [Store.shared addWorkspaceWithFolder:path];
            _browsePath = nil;
            if (self.onWorkspaceChange) { self.onWorkspaceChange(Store.shared.currentIndex); }
            [self refresh];
            return;
        }
    }

    NSPoint inGrid = [_grid convertPoint:inPanel fromView:_background];
    HubItemView *hit = [_grid itemViewAtPoint:inGrid];

    NSString *destination = [self effectiveDirectory];
    if (hit && hit.isBrowsable) {
        destination = hit.item[@"path"];
    }

    if (destination.length == 0 || optionDown) {
        // 顶层 / 按住 ⌥：只加引用，不碰磁盘
        [Store.shared addURLs:urls toIndex:Store.shared.currentIndex];
        [self refresh];
        return;
    }

    [self transferURLs:urls intoDirectory:destination move:commandDown];
    [self refresh];
}

/// 真正的落盘动作：复制 / 移动进目标目录，同名自动退让
- (void)transferURLs:(NSArray<NSURL *> *)urls intoDirectory:(NSString *)directory move:(BOOL)move {
    NSFileManager *fileManager = [NSFileManager defaultManager];
    NSInteger ok = 0;
    NSInteger failed = 0;
    for (NSURL *url in urls) {
        NSString *source = url.URLByStandardizingPath.path;
        if (source.length == 0) { continue; }
        if ([source stringByDeletingLastPathComponent].length > 0 &&
            [[source stringByDeletingLastPathComponent] isEqualToString:directory]) { continue; }
        NSString *destination = HubAvailableDestination(directory, source.lastPathComponent);
        NSError *error = nil;
        BOOL success = move
            ? [fileManager moveItemAtPath:source toPath:destination error:&error]
            : [fileManager copyItemAtPath:source toPath:destination error:&error];
        if (success) { ok++; } else { failed++; HubLog(@"transfer fail %@ -> %@: %@", source, destination, error); }
    }

    NSString *action = move ? @"移动" : @"复制";
    if (failed > 0) {
        [self flashBadgeText:[NSString stringWithFormat:@"%@ %ld 项，%ld 项失败（可能无权限）", action, (long)ok, (long)failed]];
    } else if (ok > 0) {
        [self flashBadgeText:[NSString stringWithFormat:@"已%@ %ld 项到「%@」", action, (long)ok, directory.lastPathComponent]];
    }
}

@end

