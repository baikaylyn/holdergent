// 由 Sources/HubPanelController.m 拆出（期 2，2026-11-25）。逻辑逐行搬运，仅换文件。

#import "HubPanelControllerInternal.h"

@implementation HubPanelController (DragDrop)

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
