#import "LeftPillView.h"
#import "HGCommon.h"

@implementation LeftPillView {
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

- (void)setHoveredForTest:(BOOL)hovered {
    _hovered = hovered;
    [self setNeedsDisplay:YES];
}

- (void)mouseEntered:(NSEvent *)event {
    _hovered = YES;
    [self setNeedsDisplay:YES];
    if (self.onHoverChange) { self.onHoverChange(YES); }
}

- (void)mouseExited:(NSEvent *)event {
    _hovered = NO;
    [self setNeedsDisplay:YES];
    if (self.onHoverChange) { self.onHoverChange(NO); }
}

- (void)drawRect:(NSRect)dirtyRect {
    // 竖向药丸：和左下角 L 形角标同一套浅灰配色，悬停时变粗变亮
    HubSideHandleMetrics m = HubSideHandleMetricsMake();
    CGFloat pw = _hovered ? m.pillWidth + 1.5 : m.pillWidth;
    CGFloat ph = _hovered ? m.pillHeight + 8.0 : m.pillHeight;
    NSRect pill = NSMakeRect(round((NSWidth(self.bounds) - pw) / 2.0),
                             round((NSHeight(self.bounds) - ph) / 2.0),
                             pw, ph);

    // 先垫一层略大的深色底，浅色墙纸上边缘才立得住
    NSRect outer = NSInsetRect(pill, -0.8, -0.8);
    NSBezierPath *outerPath = [NSBezierPath bezierPathWithRoundedRect:outer
                                                              xRadius:NSWidth(outer) / 2.0
                                                              yRadius:NSWidth(outer) / 2.0];
    [[NSColor colorWithWhite:0.0 alpha:(_hovered ? 0.26 : 0.18)] setFill];
    [outerPath fill];

    // 实心浅灰（≈#BABABA），与 L 形角标同色
    NSBezierPath *pillPath = [NSBezierPath bezierPathWithRoundedRect:pill
                                                             xRadius:pw / 2.0
                                                             yRadius:pw / 2.0];
    [[NSColor colorWithWhite:(_hovered ? 0.84 : 0.76) alpha:0.99] setFill];
    [pillPath fill];
}

- (void)mouseDown:(NSEvent *)event {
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
    if (fabs(dx) < 4.0) {
        // 单纯点击：由外部切换抽屉开合
        if (self.onTap) { self.onTap(); }
        return;
    }
    BOOL open = (base + dx / travel) > 0.25;
    if (self.onCommit) { self.onCommit(open); }
}

@end