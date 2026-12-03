// 由 Sources/HubPanelController.m 拆出（期 2，2026-11-25）。逻辑逐行搬运，仅换文件。

#import "HubPanelControllerInternal.h"

@implementation HubPanelController (Layout)

- (NSSize)targetSizeForCurrentContent {
    CGFloat sideMargin = 20.0;
    CGFloat topMargin = 18.0;
    CGFloat headerHeight = 30.0;
    CGFloat headerGap = 10.0;
    CGFloat searchBarHeight = 26.0;
    CGFloat searchBarGap = 6.0;
    CGFloat dividerHeight = 1.0;
    CGFloat contentGap = 8.0;
    CGFloat bottomMargin = 16.0;
    CGFloat detailBarHeight = 28.0;
    CGFloat detailGap = 8.0;
    BOOL browsing = [self isBrowsing];
    CGFloat pathChrome = browsing ? (kPathBarHeight + kPathBarGap) : 0.0;
    CGFloat chrome = topMargin + headerHeight + headerGap + searchBarHeight + searchBarGap + pathChrome + dividerHeight + contentGap + bottomMargin + detailBarHeight + detailGap;
    BOOL list = Store.shared.listViewEnabled;
    CGFloat rowHeight = list ? 40.0 : HubItemHeight();

    CGFloat width = Store.shared.preferredWidth;
    if (width <= 0) {
        if (list) {
            // 列表每行一条，宽度按固定内容宽估算，不按条目横向累加
            CGFloat maxWidth = HubMaxPanelWidth();
            width = MAX(kMinPanelWidth, MIN(maxWidth, sideMargin * 2.0 + 320.0));
        } else {
            CGFloat maxWidth = HubMaxPanelWidth();
            NSInteger count = MAX(1, (NSInteger)_grid.items.count);
            CGFloat ideal = kGridPadding * 2.0 + count * (HubItemWidth() + kGridSpacing) - kGridSpacing + 6.0;
            CGFloat maxContent = maxWidth - sideMargin * 2.0;
            width = MAX(kMinPanelWidth, MIN(maxWidth, sideMargin * 2.0 + MIN(ideal, maxContent)));
        }
    }

    CGFloat height = Store.shared.preferredHeight;
    if (height <= 0) {
        _scroll.frame = NSMakeRect(sideMargin, bottomMargin, MAX(10.0, width - sideMargin * 2.0), 140.0);
        [_grid reflowWithWidth:_scroll.contentSize.width];
        CGFloat oneRow = kGridPadding * 2.0 + rowHeight;
        height = chrome + MAX(oneRow, _grid.frame.size.height);
    }

    NSScreen *screen = [self screenForPanel];
    CGFloat maxHeight = screen ? NSHeight(screen.visibleFrame) - 80.0 : kPanelHeight;
    return NSMakeSize(MAX(460.0, width), MAX(240.0, MIN(height, maxHeight)));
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
    CGFloat searchBarHeight = 26.0;
    CGFloat searchBarGap = 6.0;
    CGFloat dividerHeight = 1.0;
    CGFloat contentGap = 8.0;
    CGFloat bottomMargin = 16.0;
    CGFloat innerWidth = MAX(10.0, w - sideMargin * 2.0);
    BOOL browsing = [self isBrowsing];

    _background.frame = NSMakeRect(0, 0, w, h);
    _tintLayer.frame = _background.bounds;

    _header.frame = NSMakeRect(sideMargin, h - topMargin - headerHeight, innerWidth, headerHeight);
    CGFloat cursorY = h - topMargin - headerHeight - headerGap;
    _searchField.frame = NSMakeRect(sideMargin, cursorY - searchBarHeight, innerWidth - 4.0, searchBarHeight);
    cursorY -= (searchBarHeight + searchBarGap);
    if (browsing) {
        _pathBar.hidden = NO;
        _pathBar.frame = NSMakeRect(sideMargin, cursorY - kPathBarHeight, innerWidth - 4.0, kPathBarHeight);
        cursorY -= (kPathBarHeight + kPathBarGap);
    } else {
        _pathBar.hidden = YES;
    }
    CGFloat dividerY = cursorY;
    _divider.frame = NSMakeRect(sideMargin, dividerY, innerWidth, dividerHeight);

    CGFloat detailBarHeight = 28.0;
    CGFloat detailGap = 8.0;
    _scroll.frame = NSMakeRect(sideMargin,
                               bottomMargin + detailBarHeight + detailGap,
                               innerWidth,
                               MAX(10.0, dividerY - contentGap - bottomMargin - detailBarHeight - detailGap));
    [_grid reflowWithWidth:_scroll.contentSize.width];

    _detailBar.frame = NSMakeRect(sideMargin, bottomMargin, innerWidth, detailBarHeight);
    _detailLabel.frame = NSMakeRect(10.0, 6.0, innerWidth - 20.0, 16.0);
    if (_scroll.contentView.bounds.origin.x != 0.0) {
        [_scroll.contentView setBoundsOrigin:NSMakePoint(0.0, _scroll.contentView.bounds.origin.y)];
    }

    if (_searchText.length > 0) {
        _emptyLabel.stringValue = [NSString stringWithFormat:@"没有匹配「%@」的项目", _searchText];
    } else {
        _emptyLabel.stringValue = browsing ? @"这个文件夹是空的" : @"把文件或文件夹拖进来，或点上方 + 新建分类";
    }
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

@end
