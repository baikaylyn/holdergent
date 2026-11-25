// 由 Sources/HolderGent.m 拆出（期 2，2026-11-25）。逻辑逐行搬运，仅换文件。

#import "HubItemView.h"
#import "Store.h"
#import "HGCommon.h"


@implementation HubItemView {
    NSPoint _dragOrigin;
}

- (instancetype)initWithItem:(NSDictionary *)item controller:(id<HubPanelActions>)controller {
    self = [super initWithFrame:NSZeroRect];
    if (!self) { return nil; }
    _item = item;
    _controller = controller;

    self.wantsLayer = YES;
    self.layer.cornerRadius = 12.0;
    if ([self.layer respondsToSelector:@selector(setCornerCurve:)]) {
        self.layer.cornerCurve = kCACornerCurveContinuous;
    }
    // 格子本身不画底：只在悬浮/拖放时浮出一层浅底，避免整屏方框
    self.layer.backgroundColor = NSColor.clearColor.CGColor;
    self.layer.borderWidth = 0.0;

    _iconView = [[NSImageView alloc] initWithFrame:NSZeroRect];
    _iconView.imageScaling = NSImageScaleProportionallyUpOrDown;
    _iconView.image = [[NSWorkspace sharedWorkspace] iconForFile:item[@"path"]];
    [self addSubview:_iconView];

    NSTextField *label = [NSTextField labelWithString:[self displayName]];
    CGFloat fontSize = MAX(9.5, MIN(14.0, 11.5 * HubIconScale()));
    label.font = [NSFont systemFontOfSize:fontSize weight:NSFontWeightMedium];
    label.textColor = HubTextPrimary();
    label.alignment = NSTextAlignmentCenter;
    label.lineBreakMode = NSLineBreakByTruncatingMiddle;
    label.maximumNumberOfLines = 2;
    label.cell.wraps = YES;
    _label = label;
    [self addSubview:_label];

    return self;
}

- (NSString *)displayName {
    NSString *last = [self.item[@"path"] lastPathComponent];
    if (last.length == 0) { return self.item[@"path"]; }
    if ([last.pathExtension.lowercaseString isEqualToString:@"app"]) {
        return last.stringByDeletingPathExtension;
    }
    return last;
}

- (NSURL *)fileURL {
    return [NSURL fileURLWithPath:self.item[@"path"]];
}

- (void)setFrame:(NSRect)frameRect {
    [super setFrame:frameRect];
    [self layoutContents];
}

- (void)layoutContents {
    CGFloat w = self.bounds.size.width;
    CGFloat h = self.bounds.size.height;
    CGFloat scale = HubIconScale();
    CGFloat side = MIN(HubIconSide(), MAX(20.0, w - 12.0));
    CGFloat topPad = round(12.0 * MAX(0.8, scale));
    self.iconView.frame = NSMakeRect(round((w - side) / 2.0), h - topPad - side, side, side);
    self.label.frame = NSMakeRect(2.0, 6.0, w - 4.0, MAX(0.0, h - topPad - side - 6.0));
}

- (void)applyIconScale {
    CGFloat fontSize = MAX(9.5, MIN(14.0, 11.5 * HubIconScale()));
    if (fabs(self.label.font.pointSize - fontSize) > 0.05) {
        self.label.font = [NSFont systemFontOfSize:fontSize weight:NSFontWeightMedium];
    }
    [self layoutContents];
}

- (BOOL)isBrowsable {
    NSNumber *flag = self.item[@"isDir"];
    if (flag) { return flag.boolValue; }
    return HubPathIsBrowsableDirectory(self.item[@"path"]);
}

- (void)setDropTarget:(BOOL)target {
    if (_dropTarget == target) { return; }
    _dropTarget = target;
    [self applyHoverVisualAnimated:YES];
}

- (void)setHovered:(BOOL)hovered animated:(BOOL)animated {
    if (_hovered == hovered) { return; }
    _hovered = hovered;
    [self applyHoverVisualAnimated:animated];
}

- (void)applyHoverVisualAnimated:(BOOL)animated {
    CGFloat scale = 1.0;
    if (_dropTarget) { scale = 1.09; }
    else if (_hovered) { scale = 1.045; }

    [CATransaction begin];
    [CATransaction setAnimationDuration:animated ? (_hovered || _dropTarget ? 0.09 : 0.12) : 0.0];
    [CATransaction setAnimationTimingFunction:[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut]];
    self.layer.transform = CATransform3DMakeScale(scale, scale, 1.0);
    self.layer.backgroundColor = (_dropTarget ? [HubAccentTeal() colorWithAlphaComponent:0.14]
                                              : [NSColor colorWithWhite:1.0 alpha:(_hovered ? 0.06 : 0.0)]).CGColor;
    self.layer.borderWidth = _dropTarget ? 1.5 : 0.0;
    self.layer.borderColor = HubAccentTeal().CGColor;
    [CATransaction commit];
}

- (void)animateInWithDelay:(NSTimeInterval)delay {
    self.layer.opacity = 1.0;

    CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
    fade.fromValue = @0.0;
    fade.toValue = @1.0;
    fade.duration = 0.26;
    fade.beginTime = CACurrentMediaTime() + delay;
    fade.fillMode = kCAFillModeBoth;
    fade.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];

    CASpringAnimation *rise = [CASpringAnimation animationWithKeyPath:@"transform.translation.y"];
    rise.fromValue = @(-10.0);
    rise.toValue = @0.0;
    rise.mass = 1.0;
    rise.stiffness = 320.0;
    rise.damping = 26.0;
    rise.beginTime = CACurrentMediaTime() + delay;
    rise.fillMode = kCAFillModeBoth;
    rise.duration = rise.settlingDuration;

    [self.layer addAnimation:fade forKey:@"fadeIn"];
    [self.layer addAnimation:rise forKey:@"riseIn"];
}

- (void)mouseDown:(NSEvent *)event {
    if (event.clickCount == 2) {
        // 文件夹进面板内浏览，其余交给默认程序（由控制器统一判定）
        [self.controller openItem:self.item];
        return;
    }
    _dragOrigin = [self convertPoint:event.locationInWindow fromView:nil];
    [CATransaction begin];
    [CATransaction setAnimationDuration:0.08];
    [CATransaction setAnimationTimingFunction:[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut]];
    self.layer.transform = CATransform3DMakeScale(0.955, 0.955, 1.0);
    [CATransaction commit];
}

- (void)mouseDragged:(NSEvent *)event {
    NSPoint point = [self convertPoint:event.locationInWindow fromView:nil];
    if (hypot(point.x - _dragOrigin.x, point.y - _dragOrigin.y) <= 3.0) { return; }

    NSPasteboardItem *pasteboardItem = [[NSPasteboardItem alloc] init];
    [pasteboardItem setString:[self fileURL].absoluteString forType:NSPasteboardTypeFileURL];
    NSDraggingItem *draggingItem = [[NSDraggingItem alloc] initWithPasteboardWriter:pasteboardItem];
    NSImage *icon = self.iconView.image ?: [[NSWorkspace sharedWorkspace] iconForFile:self.item[@"path"]];
    [draggingItem setDraggingFrame:self.iconView.frame contents:icon];
    [self beginDraggingSessionWithItems:@[draggingItem] event:event source:self];
}

- (void)mouseUp:(NSEvent *)event {
    _dragOrigin = NSZeroPoint;
    [self applyHoverVisualAnimated:YES];
}

- (NSDragOperation)draggingSession:(NSDraggingSession *)session
    sourceOperationMaskForDraggingContext:(NSDraggingContext)context {
    // 默认复制（源文件不动）；到访达/桌面时按住 ⌘ 由系统改走移动
    return NSDragOperationCopy | NSDragOperationMove;
}

- (void)draggingSession:(NSDraggingSession *)session
             endedAtPoint:(NSPoint)screenPoint
              operation:(NSDragOperation)operation {
    [self.controller hidePanel];
}

- (void)rightMouseDown:(NSEvent *)event {
    BOOL browsing = [self.item[@"mode"] isEqualToString:@"browse"];
    NSMenu *menu = [[NSMenu alloc] init];

    NSMenuItem *open = [[NSMenuItem alloc] initWithTitle:@"打开" action:@selector(openDefault:) keyEquivalent:@""];
    open.target = self;
    [menu addItem:open];

    if ([self isBrowsable]) {
        NSMenuItem *browse = [[NSMenuItem alloc] initWithTitle:@"在面板中浏览" action:@selector(browseInPanel:) keyEquivalent:@""];
        browse.target = self;
        [menu addItem:browse];
    }

    NSMenuItem *reveal = [[NSMenuItem alloc] initWithTitle:@"在访达中显示" action:@selector(revealInFinder:) keyEquivalent:@""];
    reveal.target = self;
    [menu addItem:reveal];

    [menu addItem:[NSMenuItem separatorItem]];

    if (browsing) {
        NSString *name = Store.shared.currentWorkspace[@"name"] ?: @"工作空间";
        NSMenuItem *add = [[NSMenuItem alloc] initWithTitle:[NSString stringWithFormat:@"添加到「%@」", name]
                                                     action:@selector(addToWorkspace:)
                                              keyEquivalent:@""];
        add.target = self;
        [menu addItem:add];
    } else {
        NSMenuItem *remove = [[NSMenuItem alloc] initWithTitle:@"从工作空间移除" action:@selector(removeFromWorkspace:) keyEquivalent:@""];
        remove.target = self;
        [menu addItem:remove];
    }

    NSMenuItem *copyPath = [[NSMenuItem alloc] initWithTitle:@"拷贝路径" action:@selector(copyPath:) keyEquivalent:@""];
    copyPath.target = self;
    [menu addItem:copyPath];

    NSMenuItem *trash = [[NSMenuItem alloc] initWithTitle:@"移到废纸篓" action:@selector(moveToTrash:) keyEquivalent:@""];
    trash.target = self;
    [menu addItem:trash];

    [NSMenu popUpContextMenu:menu withEvent:event forView:self];
}

- (void)openDefault:(id)sender {
    [self.controller openItem:self.item];
}

- (void)browseInPanel:(id)sender {
    [self.controller springLoadPath:self.item[@"path"]];
}

- (void)revealInFinder:(id)sender {
    [[NSWorkspace sharedWorkspace] activateFileViewerSelectingURLs:@[[self fileURL]]];
    [self.controller hidePanel];
}

- (void)addToWorkspace:(id)sender {
    [Store.shared addURLs:@[[self fileURL]] toIndex:Store.shared.currentIndex];
    [self.controller refreshContent];
}

- (void)copyPath:(id)sender {
    NSPasteboard *pasteboard = [NSPasteboard generalPasteboard];
    [pasteboard clearContents];
    [pasteboard setString:self.item[@"path"] ?: @"" forType:NSPasteboardTypeString];
}

- (void)removeFromWorkspace:(id)sender {
    [Store.shared removeItemWithID:self.item[@"id"]];
    [self.controller refreshContent];
}

- (void)moveToTrash:(id)sender {
    NSAlert *alert = [[NSAlert alloc] init];
    alert.messageText = [NSString stringWithFormat:@"把「%@」移到废纸篓？", [self displayName]];
    alert.informativeText = self.item[@"path"];
    [alert addButtonWithTitle:@"移到废纸篓"];
    [alert addButtonWithTitle:@"取消"];
    [NSApp activateIgnoringOtherApps:YES];
    if ([alert runModal] != NSAlertFirstButtonReturn) { return; }

    NSError *error = nil;
    BOOL ok = [[NSFileManager defaultManager] trashItemAtURL:[self fileURL]
                                            resultingItemURL:NULL
                                                       error:&error];
    if (ok) {
        [Store.shared removeItemWithID:self.item[@"id"]];
        [self.controller refreshContent];
    } else {
        NSAlert *failure = [[NSAlert alloc] init];
        failure.messageText = @"无法移到废纸篓";
        failure.informativeText = error.localizedDescription ?: @"";
        [failure runModal];
    }
}

@end

