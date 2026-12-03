#import "HubTabBar.h"

@implementation HubTabBar {
    CFTimeInterval _lastCycleAt;
}

- (void)scrollWheel:(NSEvent *)event {
    CGFloat delta = event.scrollingDeltaX;
    if (fabs(delta) < 1.0) { delta = event.scrollingDeltaY; }
    if (fabs(delta) < 1.0) { return; }

    // 一次滑动只切一档，节流避免连续事件快速连跳
    CFTimeInterval now = CACurrentMediaTime();
    if (now - _lastCycleAt < 0.18) { return; }
    _lastCycleAt = now;

    NSInteger dir = delta > 0 ? 1 : -1;
    if ([self.tabDelegate respondsToSelector:@selector(tabBarDidScrollDelta:)]) {
        [self.tabDelegate tabBarDidScrollDelta:dir];
    }
}

@end
