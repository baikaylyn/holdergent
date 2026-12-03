// 由 Sources/HubPanelController.m 拆出（期 2，2026-11-25）。逻辑逐行搬运，仅换文件。

#import "HubPanelControllerInternal.h"

@implementation HubPanelController (Presentation)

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
    [_panel makeKeyAndOrderFront:nil];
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

#pragma mark 左下角浮现

/// 从屏幕左下角「长」出来：锚定左下角做缩放 + 淡入，配合玻璃扫光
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

@end
