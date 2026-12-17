#import "LeftPillView.h"
#import "HGCommon.h"

@implementation LeftPillView {
    BOOL _hovered;
    BOOL _dragging;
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

- (void)resetCursorRects {
    [super resetCursorRects];
    [self addCursorRect:self.bounds cursor:[NSCursor openHandCursor]];
}

- (void)setHoveredForTest:(BOOL)hovered {
    _hovered = hovered;
    [self setNeedsDisplay:YES];
}

- (void)setDraggingForTest:(BOOL)dragging {
    _dragging = dragging;
    [self setNeedsDisplay:YES];
}

- (void)mouseEntered:(NSEvent *)event {
    _hovered = YES;
    [self setNeedsDisplay:YES];
    if (self.onHoverChange) { self.onHoverChange(YES); }
}

- (void)mouseExited:(NSEvent *)event {
    if (_dragging) { return; }
    _hovered = NO;
    [self setNeedsDisplay:YES];
    if (self.onHoverChange) { self.onHoverChange(NO); }
}

- (void)drawRect:(NSRect)dirtyRect {
    // 竖向药丸：和左下角 L 形角标同一套浅灰配色，悬停变粗变亮，抓住拖拽时再粗一圈更亮
    HubSideHandleMetrics m = HubSideHandleMetricsMake();
    BOOL active = _hovered || _dragging;
    CGFloat pw = _dragging ? m.pillWidth + 2.5 : (_hovered ? m.pillWidth + 1.5 : m.pillWidth);
    CGFloat ph = _dragging ? m.pillHeight + 14.0 : (_hovered ? m.pillHeight + 8.0 : m.pillHeight);
    NSRect pill = NSMakeRect(round((NSWidth(self.bounds) - pw) / 2.0),
                             round((NSHeight(self.bounds) - ph) / 2.0),
                             pw, ph);

    // 先垫一层略大的深色底，浅色墙纸上边缘才立得住
    NSRect outer = NSInsetRect(pill, -0.8, -0.8);
    NSBezierPath *outerPath = [NSBezierPath bezierPathWithRoundedRect:outer
                                                              xRadius:NSWidth(outer) / 2.0
                                                              yRadius:NSWidth(outer) / 2.0];
    [[NSColor colorWithWhite:0.0 alpha:(_dragging ? 0.32 : (active ? 0.26 : 0.18))] setFill];
    [outerPath fill];

    // 实心浅灰（≈#BABABA），与 L 形角标同色
    NSBezierPath *pillPath = [NSBezierPath bezierPathWithRoundedRect:pill
                                                             xRadius:pw / 2.0
                                                             yRadius:pw / 2.0];
    [[NSColor colorWithWhite:(_dragging ? 0.92 : (active ? 0.84 : 0.76)) alpha:0.99] setFill];
    [pillPath fill];
}

- (void)mouseDown:(NSEvent *)event {
    NSPoint start = [NSEvent mouseLocation];
    BOOL wasOpen = self.isOpenProvider ? self.isOpenProvider() : NO;
    // 拖动距离按面板宽度换算进度：面板平移量 = 进度 × 宽度 ≡ 手指水平位移，1:1 跟手
    CGFloat base = wasOpen ? 1.0 : 0.0;
    CGFloat travel = self.travelProvider ? self.travelProvider() : 420.0;
    if (travel < 1.0) { travel = 420.0; }

    BOOL dragging = NO;
    BOOL cursorPushed = NO;
    CGFloat velocity = 0.0;          // pt/s，向右为正
    NSPoint lastPoint = start;
    CFTimeInterval lastTime = CACurrentMediaTime();

    while (YES) {
        NSEvent *next = [self.window nextEventMatchingMask:(NSEventMaskLeftMouseDragged | NSEventMaskLeftMouseUp)];
        if (!next || next.type == NSEventTypeLeftMouseUp) { break; }

        NSPoint p = [NSEvent mouseLocation];
        CFTimeInterval now = CACurrentMediaTime();
        double dt = now - lastTime;
        if (dt > 0.001 && dt < 0.12) {
            CGFloat instant = (p.x - lastPoint.x) / dt;
            velocity = velocity * 0.6 + instant * 0.4;
        } else if (dt >= 0.12) {
            velocity = 0.0;
        }
        lastTime = now;
        lastPoint = p;

        CGFloat dx = p.x - start.x;
        if (!dragging && fabs(dx) >= 4.0) {
            dragging = YES;
            _dragging = YES;
            _hovered = YES;
            [self setNeedsDisplay:YES];
            [NSCursor.closedHandCursor push];
            cursorPushed = YES;
        }
        if (dragging) {
            CGFloat progress = MAX(0.0, MIN(1.0, base + dx / travel));
            if (self.onPull) { self.onPull(progress); }
        }
    }

    if (cursorPushed) { [NSCursor pop]; }

    CGFloat finalDx = [NSEvent mouseLocation].x - start.x;
    if (!dragging && fabs(finalDx) < 4.0) {
        // 单纯点击：由外部切换抽屉开合
        _dragging = NO;
        [self setNeedsDisplay:YES];
        if (self.onTap) { self.onTap(); }
        return;
    }

    // 松手前停顿超过 0.12s 视为没有甩动
    if (CACurrentMediaTime() - lastTime > 0.12) { velocity = 0.0; }

    _dragging = NO;
    [self setNeedsDisplay:YES];

    CGFloat raw = base + finalDx / travel;
    CGFloat progressVelocity = velocity / travel;
    BOOL open;
    if (wasOpen) {
        // 已经打开时把手贴在屏幕左缘，向左最多只能挪几 pt；所以往左一拖就算「推回去」
        if (velocity > 450.0) { open = YES; }
        else { open = (finalDx > -4.0); }
    } else if (velocity > 450.0) {
        open = YES;           // 向右甩：直接吸附打开
    } else if (velocity < -450.0) {
        open = NO;            // 向左甩：直接吸附收回
    } else {
        open = raw > 0.5;     // 否则看拉过一半没有
    }
    if (raw <= 0.0 && progressVelocity <= 0.0) { open = NO; }
    if (raw >= 1.0 && progressVelocity >= 0.0 && !(wasOpen && finalDx < -4.0)) { open = YES; }

    if (self.onCommit) { self.onCommit(open, progressVelocity); }
}

@end