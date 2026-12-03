// 由 Sources/HolderGent.m 拆出（期 2，2026-11-25）。逻辑逐行搬运，仅换文件。

#import "HubGridView.h"
#import "HubItemView.h"


@implementation HubGridView {
    NSTrackingArea *_hoverTracking;
}

- (BOOL)isFlipped { return YES; }

- (void)setItems:(NSArray<NSDictionary *> *)items {
    _items = [items copy];
    for (NSView *view in self.subviews) { [view removeFromSuperview]; }
    for (NSDictionary *item in _items) {
        HubItemView *view = [[HubItemView alloc] initWithItem:item controller:self.controller];
        view.listMode = self.listMode;
        [self addSubview:view];
    }
    [self clearHover];
    if (self.enclosingScrollView) {
        [self reflowWithWidth:self.enclosingScrollView.contentSize.width];
    }
}

/// 悬浮态由网格统一判定：任何时刻只有鼠标下那一格高亮，避免视图重建后残留
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (_hoverTracking) { [self removeTrackingArea:_hoverTracking]; }
    _hoverTracking = [[NSTrackingArea alloc] initWithRect:self.bounds
                                                  options:(NSTrackingMouseMoved | NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways | NSTrackingInVisibleRect)
                                                    owner:self
                                                 userInfo:nil];
    [self addTrackingArea:_hoverTracking];
}

- (void)mouseEntered:(NSEvent *)event {
    [self updateHoverAtPoint:[self convertPoint:event.locationInWindow fromView:nil]];
}

- (void)mouseMoved:(NSEvent *)event {
    [self updateHoverAtPoint:[self convertPoint:event.locationInWindow fromView:nil]];
}

- (void)mouseExited:(NSEvent *)event {
    [self clearHover];
}

- (void)updateHoverAtPoint:(NSPoint)point {
    for (NSView *view in self.subviews) {
        if (![view isKindOfClass:[HubItemView class]]) { continue; }
        HubItemView *itemView = (HubItemView *)view;
        [itemView setHovered:NSPointInRect(point, itemView.frame) animated:YES];
    }
}

- (void)clearHover {
    for (NSView *view in self.subviews) {
        if (![view isKindOfClass:[HubItemView class]]) { continue; }
        HubItemView *itemView = (HubItemView *)view;
        [itemView setHovered:NO animated:NO];
        [itemView setDropTarget:NO];
    }
}

- (HubItemView *)itemViewAtPoint:(NSPoint)point {
    for (NSView *view in self.subviews) {
        if (![view isKindOfClass:[HubItemView class]]) { continue; }
        if (NSPointInRect(point, view.frame)) { return (HubItemView *)view; }
    }
    return nil;
}

/// 拖拽经过时高亮「会被放进去」的那一格
- (HubItemView *)highlightDropTargetAtPoint:(NSPoint)point {
    HubItemView *found = nil;
    for (NSView *view in self.subviews) {
        if (![view isKindOfClass:[HubItemView class]]) { continue; }
        HubItemView *itemView = (HubItemView *)view;
        BOOL hit = NSPointInRect(point, itemView.frame);
        if (hit && itemView.isBrowsable) {
            found = itemView;
            [itemView setDropTarget:YES];
        } else {
            [itemView setDropTarget:NO];
        }
    }
    return found;
}

- (void)reflowWithWidth:(CGFloat)width {
    if (width <= 0) { return; }

    if (self.listMode) {
        // 列表：每行一条，图标在左、名称与副标题在右
        CGFloat rowH = 40.0;
        CGFloat usable = width - kGridPadding * 2.0;
        NSArray<NSView *> *views = self.subviews;
        for (NSInteger i = 0; i < (NSInteger)views.count; i++) {
            views[i].frame = NSMakeRect(kGridPadding,
                                        kGridPadding + i * (rowH + kGridSpacing),
                                        usable, rowH);
            if ([views[i] isKindOfClass:[HubItemView class]]) {
                [(HubItemView *)views[i] applyIconScale];
            }
        }
        NSInteger rows = MAX(1, (NSInteger)ceil((double)views.count));
        CGFloat height = kGridPadding * 2.0 + rows * rowH + (rows - 1) * kGridSpacing;
        self.columnsCount = 1;
        self.frame = NSMakeRect(0, 0, width, height);
        return;
    }

    CGFloat itemWidth = HubItemWidth();
    CGFloat itemHeight = HubItemHeight();
    CGFloat usable = width - kGridPadding * 2.0;
    NSInteger columns = MAX(1, (NSInteger)floor((usable + kGridSpacing + 3.0) / (itemWidth + kGridSpacing)));
    self.columnsCount = columns;

    NSArray<NSView *> *views = self.subviews;
    for (NSInteger index = 0; index < (NSInteger)views.count; index++) {
        NSInteger column = index % columns;
        NSInteger row = index / columns;
        views[index].frame = NSMakeRect(kGridPadding + column * (itemWidth + kGridSpacing),
                                        kGridPadding + row * (itemHeight + kGridSpacing),
                                        itemWidth,
                                        itemHeight);
        if ([views[index] isKindOfClass:[HubItemView class]]) {
            [(HubItemView *)views[index] applyIconScale];
        }
    }

    NSInteger rows = MAX(1, (NSInteger)ceil((double)views.count / (double)columns));
    CGFloat height = kGridPadding * 2.0 + rows * itemHeight + (rows - 1) * kGridSpacing;
    self.frame = NSMakeRect(0, 0, width, height);
}

@end

