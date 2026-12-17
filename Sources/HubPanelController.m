// 由 Sources/HubPanelController.m 拆出（期 2，2026-11-25）。逻辑逐行搬运，仅换文件。

#import "HubPanelControllerInternal.h"

/// 轻量 QLPreviewItem 包装：QLPreviewPanel 数据源需要遵循 QLPreviewItem 的对象
@interface HubPreviewItem : NSObject <QLPreviewItem>
@property (nonatomic, strong) NSURL *previewItemURL;
- (instancetype)initWithURL:(NSURL *)url;
@end

@implementation HubPreviewItem
- (instancetype)initWithURL:(NSURL *)url {
    self = [super init];
    if (self) { _previewItemURL = url; }
    return self;
}
@end

@implementation HubPanelController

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
    // 需要收键盘（点搜索框 / 方向键导航）时才成为 key；Nonactivating 面板不激活所属 App、不抢前台归属
    _panel.becomesKeyOnlyIfNeeded = YES;
    _panel.hidesOnDeactivate = NO;
    _panel.movableByWindowBackground = NO;
    _panel.acceptsMouseMovedEvents = YES;
    _panel.animationBehavior = NSWindowAnimationBehaviorNone;
    _panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary | NSWindowCollectionBehaviorIgnoresCycle;

    _background = [[DropEffectView alloc] initWithFrame:NSMakeRect(0, 0, kPanelWidth, kPanelHeight)];
    // 实色黑底：不用毛玻璃透出壁纸。材质仅作占位（背景由最底实色层 + 不透明 tintLayer 彻底盖住），
    // 外观锁 VibrantDark 不跟系统模式走。
    _background.material = NSVisualEffectMaterialHUDWindow;
    _background.blendingMode = NSVisualEffectBlendingModeBehindWindow;
    _background.state = NSVisualEffectStateActive;
    _background.appearance = [NSAppearance appearanceNamed:NSAppearanceNameVibrantDark];
    _background.maskImage = HubRoundedMask(kPanelRadius);
    _background.wantsLayer = YES;
    // 最底实色层：不透明近黑，盖住毛玻璃可能透出的壁纸
    _background.layer.backgroundColor = HubPageColor().CGColor;

    // 不透明实色底色层：纯色铺满，不再透出背后壁纸（非毛玻璃）
    _tintLayer = [CAGradientLayer layer];
    _tintLayer.startPoint = CGPointMake(0.5, 1.0);
    _tintLayer.endPoint = CGPointMake(0.5, 0.0);
    CGFloat tintAlpha = HubGlassTintAlpha();
    NSColor *tintBase = [HubPageColor() colorWithAlphaComponent:tintAlpha];
    _tintLayer.colors = @[(id)tintBase.CGColor, (id)tintBase.CGColor];
    _tintLayer.locations = @[@0.0, @1.0];
    [_background.layer addSublayer:_tintLayer];

    // 玻璃装饰层：层与布局保留，静态外观置为透明（原生克制风不再叠高光/压暗/扫光）
    _glassLayer = [CALayer layer];
    _glassLayer.cornerRadius = kPanelRadius;
    if ([_glassLayer respondsToSelector:@selector(setCornerCurve:)]) {
        _glassLayer.cornerCurve = kCACornerCurveContinuous;
    }
    _glassLayer.masksToBounds = YES;
    [_background.layer addSublayer:_glassLayer];

    _topSheen = [CAGradientLayer layer];
    _topSheen.colors = @[(id)[NSColor colorWithWhite:1.0 alpha:0.0].CGColor,
                         (id)[NSColor colorWithWhite:1.0 alpha:0.0].CGColor,
                         (id)[NSColor colorWithWhite:1.0 alpha:0.0].CGColor];
    _topSheen.locations = @[@0.0, @0.28, @0.60];
    _topSheen.startPoint = CGPointMake(0.5, 1.0);
    _topSheen.endPoint = CGPointMake(0.5, 0.0);
    [_glassLayer addSublayer:_topSheen];

    _bottomShade = [CAGradientLayer layer];
    _bottomShade.colors = @[(id)[NSColor colorWithWhite:0.0 alpha:0.0].CGColor,
                            (id)[NSColor colorWithWhite:0.0 alpha:0.0].CGColor];
    _bottomShade.locations = @[@0.55, @1.0];
    _bottomShade.startPoint = CGPointMake(0.5, 1.0);
    _bottomShade.endPoint = CGPointMake(0.5, 0.0);
    [_glassLayer addSublayer:_bottomShade];

    _sweepLayer = [CAGradientLayer layer];
    _sweepLayer.colors = @[(id)[NSColor colorWithWhite:1.0 alpha:0.0].CGColor,
                           (id)[NSColor colorWithWhite:1.0 alpha:0.05].CGColor,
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

    _tabStack = [[HubTabBar alloc] initWithFrame:NSZeroRect];
    _tabStack.tabDelegate = (id<HubTabBarDelegate>)self;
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

    // 排序方式菜单按钮：手动 / 名称 / 日期 / 类型 / 大小
    NSImage *sortGlyph = [NSImage imageWithSystemSymbolName:@"arrow.up.arrow.down" accessibilityDescription:@"排序方式"];
    sortGlyph = [sortGlyph imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:12.0 weight:NSFontWeightSemibold]];
    _sortButton = [NSButton buttonWithImage:sortGlyph target:self action:@selector(sortMenuTapped:)];
    _sortButton.bordered = NO;
    _sortButton.imagePosition = NSImageOnly;
    _sortButton.translatesAutoresizingMaskIntoConstraints = NO;
    [_sortButton.widthAnchor constraintEqualToConstant:26.0].active = YES;
    [_sortButton.heightAnchor constraintEqualToConstant:26.0].active = YES;
    _sortButton.toolTip = @"排序方式";
    _sortButton.wantsLayer = YES;
    _sortButton.layer.cornerRadius = 13.0;
    if ([_sortButton.layer respondsToSelector:@selector(setCornerCurve:)]) {
        _sortButton.layer.cornerCurve = kCACornerCurveContinuous;
    }
    _sortButton.layer.backgroundColor = HubCardColor().CGColor;
    _sortButton.layer.borderWidth = 1.0;
    _sortButton.layer.borderColor = HubCardStroke().CGColor;
    if ([_sortButton respondsToSelector:@selector(setContentTintColor:)]) {
        _sortButton.contentTintColor = HubTextSecondary();
    }

    // 网格 / 列表视图切换按钮
    NSImage *toggleGlyph = [NSImage imageWithSystemSymbolName:@"list.bullet" accessibilityDescription:@"切换视图"];
    toggleGlyph = [toggleGlyph imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:12.0 weight:NSFontWeightSemibold]];
    _viewToggleButton = [NSButton buttonWithImage:toggleGlyph target:self action:@selector(viewToggleTapped:)];
    _viewToggleButton.bordered = NO;
    _viewToggleButton.imagePosition = NSImageOnly;
    _viewToggleButton.translatesAutoresizingMaskIntoConstraints = NO;
    [_viewToggleButton.widthAnchor constraintEqualToConstant:26.0].active = YES;
    [_viewToggleButton.heightAnchor constraintEqualToConstant:26.0].active = YES;
    _viewToggleButton.toolTip = @"切换网格 / 列表视图";
    _viewToggleButton.wantsLayer = YES;
    _viewToggleButton.layer.cornerRadius = 13.0;
    if ([_viewToggleButton.layer respondsToSelector:@selector(setCornerCurve:)]) {
        _viewToggleButton.layer.cornerCurve = kCACornerCurveContinuous;
    }
    _viewToggleButton.layer.backgroundColor = HubCardColor().CGColor;
    _viewToggleButton.layer.borderWidth = 1.0;
    _viewToggleButton.layer.borderColor = HubCardStroke().CGColor;
    if ([_viewToggleButton respondsToSelector:@selector(setContentTintColor:)]) {
        _viewToggleButton.contentTintColor = HubTextSecondary();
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

    [self refreshViewToggleIcon];
    _header = [NSStackView stackViewWithViews:@[_tabStack, _addButton, spacer, _viewToggleButton, _sortButton, _sizeGlyph, _sizeSlider]];
    _header.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    _header.spacing = 10.0;
    _header.alignment = NSLayoutAttributeCenterY;
    _header.distribution = NSStackViewDistributionFill;
    _header.edgeInsets = NSEdgeInsetsMake(0, 0, 0, 2);
    // 头部靠手写 frame 定位：必须关掉「由约束决定尺寸」，否则整条会塌成内容宽度、滑轨挤到中间
    _header.translatesAutoresizingMaskIntoConstraints = YES;
    _header.autoresizingMask = NSViewNotSizable;
    [_background addSubview:_header];

    // 面板内搜索：按名称实时过滤当前分类内容
    _searchField = [[NSSearchField alloc] initWithFrame:NSZeroRect];
    _searchField.placeholderString = @"搜索项目";
    _searchField.font = [NSFont systemFontOfSize:11.5 weight:NSFontWeightRegular];
    _searchField.textColor = HubTextPrimary();
    _searchField.bezelStyle = NSTextFieldRoundedBezel;
    _searchField.focusRingType = NSFocusRingTypeNone;
    _searchField.target = self;
    _searchField.action = @selector(searchFieldChanged:);
    _searchField.delegate = (id<NSSearchFieldDelegate>)self;
    _searchField.wantsLayer = YES;
    _searchField.layer.cornerRadius = 10.0;
    if ([_searchField.layer respondsToSelector:@selector(setCornerCurve:)]) {
        _searchField.layer.cornerCurve = kCACornerCurveContinuous;
    }
    _searchField.layer.borderWidth = 1.0;
    _searchField.layer.borderColor = [NSColor colorWithWhite:1.0 alpha:0.08].CGColor;
    _searchField.backgroundColor = [NSColor colorWithWhite:1.0 alpha:0.05];
    [_background addSubview:_searchField];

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
    _divider.layer.backgroundColor = [NSColor colorWithWhite:1.0 alpha:0.08].CGColor;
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

    // 底部选中条目元信息详情条（常驻占位，选中后填类型/大小/修改时间/路径）
    _detailBar = [[NSView alloc] initWithFrame:NSZeroRect];
    _detailBar.wantsLayer = YES;
    _detailBar.layer.cornerRadius = 10.0;
    if ([_detailBar.layer respondsToSelector:@selector(setCornerCurve:)]) {
        _detailBar.layer.cornerCurve = kCACornerCurveContinuous;
    }
    _detailBar.layer.backgroundColor = HubItemCardColor().CGColor;
    _detailBar.layer.borderWidth = 1.0;
    _detailBar.layer.borderColor = HubCardStroke().CGColor;
    _detailLabel = [NSTextField labelWithString:@""];
    _detailLabel.font = [NSFont systemFontOfSize:10.0 weight:NSFontWeightRegular];
    _detailLabel.textColor = HubTextSecondary();
    _detailLabel.alignment = NSTextAlignmentLeft;
    _detailLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
    _detailLabel.cell.wraps = NO;
    [_detailBar addSubview:_detailLabel];
    [_background addSubview:_detailBar];

    // 拖入提示条：告诉用户这一下会「加引用 / 复制 / 移动」到哪里
    _dropBadge = [[NSView alloc] initWithFrame:NSZeroRect];
    _dropBadge.wantsLayer = YES;
    _dropBadge.layer.cornerRadius = 13.0;
    if ([_dropBadge.layer respondsToSelector:@selector(setCornerCurve:)]) {
        _dropBadge.layer.cornerCurve = kCACornerCurveContinuous;
    }
    // 浅底上提示条垫一块浅控件底，标签用深灰字，青边描出拖放目标
    _dropBadge.layer.backgroundColor = HubCardColor().CGColor;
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
    _grid.listMode = Store.shared.listViewEnabled;
    _grid.items = [self sortedItemsFromItems:[self filteredItemsFromItems:[self currentDisplayItems]]];
    [self refreshDirectoryWatcher];
    // 内容变化后钳制选中下标，避免旧选中越界，并按新网格重绘描边
    if (_selectedIndex >= (NSInteger)_grid.items.count) { _selectedIndex = -1; }
    [self updateSelectionVisual];
    [self updateRunningIndicators];
    [self ensureRunningPolling];
    if (self.onContentReloaded) { self.onContentReloaded(); }
}

/// 面板可见期间低频刷新运行指示点；不可见即停
- (void)ensureRunningPolling {
    if (_runningTimer) { return; }
    __weak typeof(self) weakSelf = self;
    _runningTimer = [NSTimer scheduledTimerWithTimeInterval:1.5 repeats:YES block:^(NSTimer *timer) {
        HubPanelController *strongSelf = weakSelf;
        if (!strongSelf) { [timer invalidate]; return; }
        if (!strongSelf->_panel.isVisible) { [strongSelf stopRunningPolling]; return; }
        [strongSelf updateRunningIndicators];
    }];
}

- (void)stopRunningPolling {
    [_runningTimer invalidate];
    _runningTimer = nil;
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
        tab.contextMenuItems = [self tabContextMenuItemsForIndex:i];
        [_tabStack addArrangedSubview:tab];
    }
}

- (NSArray<HubContextMenuItem *> *)tabContextMenuItemsForIndex:(NSInteger)index {
    __weak HubPanelController *weakSelf = self;
    NSMutableArray<HubContextMenuItem *> *items = [NSMutableArray array];

    [items addObject:[HubContextMenuItem itemWithTitle:@"重命名…"
                                                symbol:@"pencil"
                                               handler:^{ [weakSelf renameWorkspaceFromMenu:index]; }]];

    [items addObject:[HubContextMenuItem itemWithTitle:@"添加文件到此处…"
                                                symbol:@"folder.badge.plus"
                                               handler:^{ [weakSelf addFilesToWorkspaceFromMenu:index]; }]];

    NSString *folder = nil;
    if (index >= 0 && index < (NSInteger)Store.shared.workspaces.count) {
        NSString *candidate = Store.shared.workspaces[index][@"folder"];
        if ([candidate isKindOfClass:[NSString class]] && candidate.length > 0) { folder = candidate; }
    }
    if (folder) {
        [items addObject:[HubContextMenuItem itemWithTitle:@"在访达中显示这个文件夹"
                                                    symbol:@"folder"
                                                   handler:^{ [weakSelf revealWorkspaceFolderFromMenu:index]; }]];
    }

    if (index == Store.shared.currentIndex && [self hasMissingItems]) {
        [items addObject:[HubContextMenuItem itemWithTitle:@"清理失效条目"
                                                    symbol:@"sparkles"
                                                   handler:^{ [weakSelf cleanMissingItems:nil]; }]];
    }
    [items addObject:[HubContextMenuItem separatorItem]];

    HubContextMenuItem *remove = [HubContextMenuItem itemWithTitle:@"删除这个分类"
                                                             symbol:@"trash"
                                                             detail:nil
                                                        destructive:YES
                                                            handler:^{ [weakSelf deleteWorkspaceFromMenu:index]; }];
    remove.enabled = (Store.shared.workspaces.count > 1);
    [items addObject:remove];

    return items;
}

- (void)revealWorkspaceFolderFromMenu:(NSInteger)index {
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


- (BOOL)isBrowsing {
    return _browsePath.length > 0;
}

- (NSString *)browsePath {
    return _browsePath;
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

- (void)hide {
    HubLog(@"hide called visible=%d", _panel.isVisible);
    [HubContextMenu dismiss];
    [self closePreviewPanel];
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

- (void)newWorkspaceTapped:(id)sender {
    NSString *name = [self promptNameWithTitle:@"新建空分类" defaultName:@"新分类" hint:@"建好后可以把文件或文件夹拖进去。"];
    if (name.length == 0) { return; }
    [Store.shared addWorkspaceNamed:name];
    _browsePath = nil;
    if (self.onWorkspaceChange) { self.onWorkspaceChange(Store.shared.currentIndex); }
    [self refresh];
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

- (void)presentLeftDrawer {
    HubLog(@"presentLeftDrawer");
    if (!_leftDockMode || _leftProgress < 0.99) {
        if (!_leftDockMode) { [self beginLeftPresentation]; }
        [self animateLeftToProgress:1.0 duration:0.26];
    }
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

- (void)retractLeftDrawer {
    HubLog(@"retractLeftDrawer");
    if (!_leftDockMode) { return; }
    [self animateLeftToProgress:0.0 duration:0.2];
}

- (void)setLeftPullProgress:(CGFloat)progress {
    // 拖拽接管：立刻停掉上一次松手还在跑的吸附动画，避免和手指打架
    [_leftTimer invalidate];
    _leftTimer = nil;
    if (!_leftDockMode) { [self beginLeftPresentation]; }
    _leftProgress = MAX(0.0, MIN(1.0, progress));
    [self applyLeftFrame];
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

    // 左侧把手开着时，面板从左侧抽屉拉出（竖直居中贴着把手）；关掉才用居中弹窗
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
    [_panel makeKeyAndOrderFront:nil];
    [self layoutForCurrentSize];

    if (self.onPresentationChange) { self.onPresentationChange(YES); }
    [self animateCornerPop];
    [self playGlassSweep];
    [self animateItemsIn];
}

- (void)stripLayerAnimations:(CALayer *)layer {
    if (!layer) { return; }
    [layer removeAllAnimations];
    for (CALayer *child in layer.sublayers) {
        [self stripLayerAnimations:child];
    }
}

- (void)hidePanel {
    [self hide];
}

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
    NSString *identifier = item[@"id"];
    if (identifier.length > 0) { [Store.shared markItemOpened:identifier]; }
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

#pragma mark 排序与拖拽重排

- (BOOL)canReorderCurrentWorkspace {
    // 仅「手动顺序 + 引用型分类 + 顶层」支持内部拖拽换位；其余拖拽仍走文件拖出
    if (Store.shared.sortMode != HubSortManual) { return NO; }
    if ([self isBrowsing]) { return NO; }
    if ([self workspaceRootFolder].length > 0) { return NO; }
    return YES;
}

- (id)itemViewAtWindowPoint:(NSPoint)windowPoint {
    NSPoint p = [_grid convertPoint:windowPoint fromView:nil];
    for (NSView *v in _grid.subviews) {
        if ([v isKindOfClass:[HubItemView class]] && NSPointInRect(p, v.frame)) { return v; }
    }
    return nil;
}

- (void)reorderItemView:(id)sourceView toItemView:(id)targetView {
    NSString *sourceID = [(HubItemView *)sourceView item][@"id"];
    NSString *targetID = [(HubItemView *)targetView item][@"id"];
    if (sourceID.length == 0 || targetID.length == 0 || [sourceID isEqual:targetID]) { return; }
    [Store.shared moveItemWithID:sourceID beforeItemID:targetID];
    [self reloadContentSync];
    [self layoutForCurrentSize];
}

- (void)togglePinItem:(NSDictionary *)item {
    NSString *identifier = item[@"id"];
    if (identifier.length == 0) { return; }
    BOOL nowPinned = ![Store.shared isItemPinnedWithID:identifier];
    [Store.shared setItemPinned:nowPinned itemID:identifier];
    [self reloadContentSync];
    [self layoutForCurrentSize];
}

- (void)copyFileToPasteboard:(NSDictionary *)item {
    NSURL *url = [NSURL fileURLWithPath:item[@"path"]];
    NSPasteboard *pb = [NSPasteboard generalPasteboard];
    [pb clearContents];
    [pb writeObjects:@[url]];
}

- (void)hideItem:(NSDictionary *)item {
    NSString *identifier = item[@"id"];
    if (identifier.length == 0) { return; }
    [Store.shared setItemHidden:YES itemID:identifier];
    [self reloadContentSync];
    [self layoutForCurrentSize];
}

- (void)selectItemWithID:(NSString *)identifier {
    if (identifier.length == 0) { return; }
    NSInteger index = -1;
    for (NSInteger i = 0; i < (NSInteger)_grid.items.count; i++) {
        if ([_grid.items[i][@"id"] isEqual:identifier]) { index = i; break; }
    }
    if (index < 0) { return; }
    if (_selectedIndex != index) {
        _selectedIndex = index;
        [self updateSelectionVisual];
    }
}

- (void)bindHotKeyForItem:(NSDictionary *)item {
    if (item[@"id"] == nil) { return; }
    if (self.onBindHotKey) { self.onBindHotKey(item); }
}

- (void)clearHotKeyForItem:(NSDictionary *)item {
    NSString *identifier = item[@"id"];
    if (identifier.length == 0) { return; }
    [Store.shared clearItemHotKey:identifier];
    if (self.onHotKeyBindingChanged) { self.onHotKeyBindingChanged(identifier); }
}

- (void)previewItem:(NSDictionary *)item {
    [self presentPreviewForItem:item];
}

#pragma mark - QLPreviewPanelDataSource

- (NSInteger)numberOfPreviewItemsInPreviewPanel:(QLPreviewPanel *)panel {
    return (NSInteger)_previewURLs.count;
}

- (id<QLPreviewItem>)previewPanel:(QLPreviewPanel *)panel previewItemAtIndex:(NSInteger)index {
    if (index < 0 || index >= (NSInteger)_previewURLs.count) { return nil; }
    return [[HubPreviewItem alloc] initWithURL:_previewURLs[index]];
}
@end
