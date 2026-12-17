// 由 Sources/HolderGent.m 拆出（期 2，2026-11-25）。逻辑逐行搬运，仅换文件。

#import "LeftHandleView.h"
#import "HGCommon.h"


@implementation LeftHandleView {
    BOOL _hovered;
    NSTrackingArea *_area;
}

- (instancetype)initWithFrame:(NSRect)frameRect {
    self = [super initWithFrame:frameRect];
    if (self) { self.wantsLayer = YES; }
    return self;
}

- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (_area) { [self removeTrackingArea:_area]; }
    _area = [[NSTrackingArea alloc] initWithRect:self.bounds
                                         options:(NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways | NSTrackingInVisibleRect)
                                           owner:self
                                        userInfo:nil];
    [self addTrackingArea:_area];
}

- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }

/// 异形命中：只让 L 形两条臂接收鼠标，臂外的透明区域返回 nil 穿透到底层窗口，
/// 避免整块把手矩形（默认 120×120）挡住左下角桌面 / Dock 的点击。
- (NSView *)hitTest:(NSPoint)point {
    NSView *hit = [super hitTest:point];
    if (!hit) { return nil; }
    HubHandleMetrics m = HubHandleMetricsForScale(self.handleScale > 0 ? self.handleScale : 1.0);
    CGFloat half = m.thickness / 2.0 + 4.0;   // 命中半宽，略宽于描边便于点中
    BOOL onVertical   = (point.x <= half) && (point.y >= 0) && (point.y <= m.arm);
    BOOL onHorizontal = (point.y <= half) && (point.x >= 0) && (point.x <= m.arm);
    return (onVertical || onHorizontal) ? self : nil;
}

- (void)setHoveredForTest:(BOOL)hovered {
    _hovered = hovered;
    [self setNeedsDisplay:YES];
}

- (void)mouseEntered:(NSEvent *)event {
    _hovered = YES;
    [self setNeedsDisplay:YES];
}

- (void)mouseExited:(NSEvent *)event {
    _hovered = NO;
    [self setNeedsDisplay:YES];
}

- (void)drawRect:(NSRect)dirtyRect {
    // 左下角的 L 形角标：左臂竖直、下臂水平，圆头圆角，用一条描边路径画出来
    // （两段圆角矩形叠着画会在拐角处叠加出更亮的一块，所以走 stroke 而不是 fill）
    HubHandleMetrics m = HubHandleMetricsForScale(self.handleScale > 0 ? self.handleScale : 1.0);
    CGFloat t = _hovered ? m.thickness + 1.0 : m.thickness;
    CGFloat mid = t / 2.0;                                        // 描边中心压在屏幕边上 → 内外沿贴齐
    CGFloat arm = _hovered ? m.arm + 8.0 : m.arm;

    NSBezierPath *path = [NSBezierPath bezierPath];
    [path moveToPoint:NSMakePoint(mid, arm)];                     // 左臂上端
    [path lineToPoint:NSMakePoint(mid, mid)];                     // 拐角
    [path lineToPoint:NSMakePoint(arm, mid)];                     // 下臂右端
    path.lineCapStyle = NSLineCapStyleRound;
    path.lineJoinStyle = NSLineJoinStyleRound;

    path.lineWidth = t + 1.4;                                     // 垫一层深色描边，浅色墙纸上边缘才立得住
    [[NSColor colorWithWhite:0.0 alpha:(_hovered ? 0.26 : 0.18)] setStroke];
    [path stroke];

    // 实心浅灰（≈#BABABA，和参考小条取色一致）比半透明白更「亮」，压在深色墙纸上也不发灰
    path.lineWidth = t;
    [[NSColor colorWithWhite:(_hovered ? 0.84 : 0.76) alpha:0.99] setStroke];
    [path stroke];
}

- (void)mouseDown:(NSEvent *)event {
    if (event.modifierFlags & NSEventModifierFlagOption) {
        [self resizeByDragging];
        return;
    }
    NSPoint start = [NSEvent mouseLocation];
    BOOL wasOpen = self.isOpenProvider ? self.isOpenProvider() : NO;
    CGFloat base = wasOpen ? 1.0 : 0.0;
    CGFloat travel = 420.0;

    while (YES) {
        NSEvent *next = [self.window nextEventMatchingMask:(NSEventMaskLeftMouseDragged | NSEventMaskLeftMouseUp)];
        if (!next || next.type == NSEventTypeLeftMouseUp) { break; }
        CGFloat dx = [NSEvent mouseLocation].x - start.x;
        CGFloat progress = MAX(0.0, MIN(1.0, base + dx / travel));
        if (self.onPull) { self.onPull(progress); }
    }

    CGFloat dx = [NSEvent mouseLocation].x - start.x;
    BOOL tap = fabs(dx) < 4.0;
    if (tap && self.onTap) { self.onTap(); return; }   // 点击走呼出方式，不进抽屉拖动流程
    BOOL open = tap ? !wasOpen : ((base + dx / travel) > 0.25);
    if (self.onCommit) { self.onCommit(open); }
}

/// ⌥ 拖动改大小：往右上拖变大、往左下拖变小，松手即记住
- (void)resizeByDragging {
    NSPoint start = [NSEvent mouseLocation];
    CGFloat startScale = self.handleScale > 0 ? self.handleScale : 1.0;
    while (YES) {
        NSEvent *next = [self.window nextEventMatchingMask:(NSEventMaskLeftMouseDragged | NSEventMaskLeftMouseUp)];
        if (!next || next.type == NSEventTypeLeftMouseUp) { break; }
        NSPoint now = [NSEvent mouseLocation];
        CGFloat delta = ((now.x - start.x) + (now.y - start.y)) / 240.0;
        if (self.onScaleChange) { self.onScaleChange(startScale + delta); }
    }
}

@end

