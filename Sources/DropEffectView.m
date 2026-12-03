// 由 Sources/HolderGent.m 拆出（期 2，2026-11-25）。逻辑逐行搬运，仅换文件。

#import "DropEffectView.h"


@implementation DropEffectView {
    NSTrackingArea *_edgeTracking;
    NSUInteger _hoverMask;
    CAShapeLayer *_edgeHintLayer;
}

- (instancetype)initWithFrame:(NSRect)frameRect {
    self = [super initWithFrame:frameRect];
    if (self) {
        [self registerForDraggedTypes:@[NSPasteboardTypeFileURL]];
    }
    return self;
}

- (BOOL)acceptsFirstMouse:(NSEvent *)event {
    return YES;
}

- (void)setFrameSize:(NSSize)newSize {
    [super setFrameSize:newSize];
    _edgeHintLayer.frame = self.bounds;
}

- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (_edgeTracking) { [self removeTrackingArea:_edgeTracking]; }
    _edgeTracking = [[NSTrackingArea alloc] initWithRect:self.bounds
                                                 options:(NSTrackingMouseMoved | NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways | NSTrackingInVisibleRect)
                                                   owner:self
                                                userInfo:nil];
    [self addTrackingArea:_edgeTracking];
}

- (void)mouseMoved:(NSEvent *)event {
    NSUInteger mask = [self edgeMaskAtPoint:[self convertPoint:event.locationInWindow fromView:nil]];
    if (mask == _hoverMask) { return; }
    _hoverMask = mask;
    [self updateEdgeHint];
}

- (void)mouseExited:(NSEvent *)event {
    if (_hoverMask == 0) { return; }
    _hoverMask = 0;
    [self updateEdgeHint];
}

/// 鼠标贴到哪条边，就把那条边描出来，告诉用户这里可以拖
- (void)updateEdgeHint {
    if (!_edgeHintLayer) {
        _edgeHintLayer = [CAShapeLayer layer];
        _edgeHintLayer.strokeColor = [HubAccentTeal() colorWithAlphaComponent:0.55].CGColor;
        _edgeHintLayer.fillColor = nil;
        _edgeHintLayer.lineWidth = 3.0;
        _edgeHintLayer.lineCap = kCALineCapRound;
        [self.layer addSublayer:_edgeHintLayer];
    }
    _edgeHintLayer.frame = self.bounds;
    if (_hoverMask == 0) {
        _edgeHintLayer.path = NULL;
        return;
    }

    NSRect b = NSInsetRect(self.bounds, 7.0, 7.0);
    CGFloat corner = kPanelRadius - 2.0;
    CGMutablePathRef path = CGPathCreateMutable();
    if (_hoverMask & 1) {
        CGPathMoveToPoint(path, NULL, NSMinX(b), NSMinY(b) + corner);
        CGPathAddLineToPoint(path, NULL, NSMinX(b), NSMaxY(b) - corner);
    }
    if (_hoverMask & 2) {
        CGPathMoveToPoint(path, NULL, NSMaxX(b), NSMinY(b) + corner);
        CGPathAddLineToPoint(path, NULL, NSMaxX(b), NSMaxY(b) - corner);
    }
    if (_hoverMask & 4) {
        CGPathMoveToPoint(path, NULL, NSMinX(b) + corner, NSMinY(b));
        CGPathAddLineToPoint(path, NULL, NSMaxX(b) - corner, NSMinY(b));
    }
    if (_hoverMask & 8) {
        CGPathMoveToPoint(path, NULL, NSMinX(b) + corner, NSMaxY(b));
        CGPathAddLineToPoint(path, NULL, NSMaxX(b) - corner, NSMaxY(b));
    }
    _edgeHintLayer.path = path;
    CGPathRelease(path);
}

- (NSArray<NSURL *> *)fileURLsFromSender:(id<NSDraggingInfo>)sender {
    NSDictionary *options = @{ NSPasteboardURLReadingFileURLsOnlyKey: @YES };
    NSArray *urls = [sender.draggingPasteboard readObjectsForClasses:@[[NSURL class]] options:options];
    return [urls isKindOfClass:[NSArray class]] ? urls : @[];
}

/// ⌘ 时游标显示「移动」，否则「拷贝」，与真正落盘的动作保持一致
- (NSDragOperation)operationForModifiers {
    return ([NSEvent modifierFlags] & NSEventModifierFlagCommand) ? NSDragOperationMove : NSDragOperationCopy;
}

- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)sender {
    if (self.onDragEnter) { self.onDragEnter([self fileURLsFromSender:sender]); }
    return [self operationForModifiers];
}

- (NSDragOperation)draggingUpdated:(id<NSDraggingInfo>)sender {
    if (self.onDragMove) { self.onDragMove([self convertPoint:sender.draggingLocation fromView:nil]); }
    return [self operationForModifiers];
}

- (void)draggingExited:(id<NSDraggingInfo>)sender {
    if (self.onDragExit) { self.onDragExit(); }
}

- (void)draggingEnded:(id<NSDraggingInfo>)sender {
    if (self.onDragExit) { self.onDragExit(); }
}

- (BOOL)performDragOperation:(id<NSDraggingInfo>)sender {
    NSArray *urls = [self fileURLsFromSender:sender];
    if (self.onDragExit) { self.onDragExit(); }
    if (urls.count == 0) { return NO; }
    if (self.onFiles) { self.onFiles(urls); }
    return YES;
}

#pragma mark 边缘缩放

- (void)resetCursorRects {
    [super resetCursorRects];
    NSRect bounds = self.bounds;
    CGFloat margin = 14.0;

    [self addCursorRect:NSMakeRect(0, margin, margin, bounds.size.height - margin * 2.0)
                 cursor:[NSCursor resizeLeftRightCursor]];
    [self addCursorRect:NSMakeRect(bounds.size.width - margin, margin, margin, bounds.size.height - margin * 2.0)
                 cursor:[NSCursor resizeLeftRightCursor]];
    [self addCursorRect:NSMakeRect(margin, 0, bounds.size.width - margin * 2.0, margin)
                 cursor:[NSCursor resizeUpDownCursor]];
    [self addCursorRect:NSMakeRect(margin, bounds.size.height - margin, bounds.size.width - margin * 2.0, margin)
                 cursor:[NSCursor resizeUpDownCursor]];
}

/// 1=左 2=右 4=下 8=上
- (NSUInteger)edgeMaskAtPoint:(NSPoint)point {
    CGFloat margin = 14.0;
    NSRect bounds = self.bounds;
    NSUInteger mask = 0;
    if (point.x <= margin) { mask |= 1; }
    if (point.x >= bounds.size.width - margin) { mask |= 2; }
    if (point.y <= margin) { mask |= 4; }
    if (point.y >= bounds.size.height - margin) { mask |= 8; }
    return mask;
}

- (void)mouseDown:(NSEvent *)event {
    NSPoint point = [self convertPoint:event.locationInWindow fromView:nil];
    NSUInteger mask = [self edgeMaskAtPoint:point];
    if (mask == 0) {
        [super mouseDown:event];
        return;
    }

    NSWindow *window = self.window;
    if (!window) { return; }

    NSRect startFrame = window.frame;
    NSPoint startMouse = [NSEvent mouseLocation];
    CGFloat minWidth = 460.0;
    CGFloat minHeight = 240.0;

    while (YES) {
        NSEvent *next = [window nextEventMatchingMask:(NSEventMaskLeftMouseDragged | NSEventMaskLeftMouseUp)];
        if (!next || next.type == NSEventTypeLeftMouseUp) { break; }

        NSPoint current = [NSEvent mouseLocation];
        CGFloat dx = current.x - startMouse.x;
        CGFloat dy = current.y - startMouse.y;
        NSRect frame = startFrame;

        if (mask & 1) { frame.origin.x += dx; frame.size.width -= dx; }
        if (mask & 2) { frame.size.width += dx; }
        if (mask & 4) { frame.origin.y += dy; frame.size.height -= dy; }
        if (mask & 8) { frame.size.height += dy; }

        if (frame.size.width < minWidth) {
            if (mask & 1) { frame.origin.x = NSMaxX(startFrame) - minWidth; }
            frame.size.width = minWidth;
        }
        if (frame.size.height < minHeight) {
            if (mask & 4) { frame.origin.y = NSMaxY(startFrame) - minHeight; }
            frame.size.height = minHeight;
        }

        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        [window setFrame:frame display:YES];
        if (self.onLiveResize) { self.onLiveResize(); }
        [CATransaction commit];
    }

    if (self.onResizeFinished) { self.onResizeFinished(window.frame.size); }
}

@end

