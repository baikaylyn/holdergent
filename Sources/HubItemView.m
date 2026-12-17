// 由 Sources/HolderGent.m 拆出（期 2，2026-11-25）。逻辑逐行搬运，仅换文件。

#import "HubItemView.h"
#import "Store.h"
#import "HGCommon.h"
#import "HubContextMenu.h"


@implementation HubItemView {
    NSPoint _dragOrigin;
    BOOL _selected;
}

- (instancetype)initWithItem:(NSDictionary *)item controller:(id<HubPanelActions>)controller {
    self = [super initWithFrame:NSZeroRect];
    if (!self) { return nil; }
    _item = item;
    _controller = controller;

    self.wantsLayer = YES;
    self.layer.cornerRadius = 14.0;
    if ([self.layer respondsToSelector:@selector(setCornerCurve:)]) {
        self.layer.cornerCurve = kCACornerCurveContinuous;
    }
    // 极简无托底：默认不垫卡片底、不描边、不投影，图标直接落在毛玻璃上；
    // 悬浮 / 选中 / 拖放时在 applyHoverVisualAnimated 逐层加极淡中性或青染底。
    self.layer.shadowOpacity = 0.0;
    self.layer.backgroundColor = HubItemCardColor().CGColor;
    self.layer.borderWidth = 0.0;
    self.layer.borderColor = HubItemCardStroke().CGColor;

    _iconView = [[NSImageView alloc] initWithFrame:NSZeroRect];
    _iconView.imageScaling = NSImageScaleProportionallyUpOrDown;
    _iconView.image = [[NSWorkspace sharedWorkspace] iconForFile:item[@"path"]];
    [self addSubview:_iconView];

    NSTextField *label = [NSTextField labelWithString:[self displayName]];
    CGFloat fontSize = MAX(9.5, MIN(14.0, 11.5 * HubIconScale()));
    label.font = [NSFont systemFontOfSize:fontSize weight:NSFontWeightRegular];
    label.textColor = HubTextPrimary();
    label.alignment = NSTextAlignmentCenter;
    label.lineBreakMode = NSLineBreakByTruncatingMiddle;
    label.maximumNumberOfLines = 1;
    label.cell.wraps = NO;
    _label = label;
    [self addSubview:_label];

    NSTextField *sub = [NSTextField labelWithString:[self subtitleText]];
    CGFloat subSize = MAX(8.0, MIN(10.0, 8.5 * HubIconScale()));
    sub.font = [NSFont systemFontOfSize:subSize weight:NSFontWeightRegular];
    sub.textColor = HubTextSecondary();
    sub.alignment = NSTextAlignmentCenter;
    sub.lineBreakMode = NSLineBreakByTruncatingMiddle;
    sub.maximumNumberOfLines = 1;
    sub.cell.wraps = NO;
    _subLabel = sub;
    [self addSubview:_subLabel];

    // 运行中指示点：默认隐藏，仅 .app 条目在运行时显示；去掉白边，贴图标右上角更精致
    _runningDot = [[NSView alloc] initWithFrame:NSZeroRect];
    _runningDot.wantsLayer = YES;
    _runningDot.layer.cornerRadius = 3.5;
    if ([_runningDot.layer respondsToSelector:@selector(setCornerCurve:)]) {
        _runningDot.layer.cornerCurve = kCACornerCurveContinuous;
    }
    _runningDot.layer.backgroundColor = HubAccentTeal().CGColor;
    _runningDot.layer.borderWidth = 0.0;
    _runningDot.hidden = YES;
    [self addSubview:_runningDot];

    [self applyMissingVisual];
    return self;
}

- (void)setListMode:(BOOL)listMode {
    _listMode = listMode;
    self.layer.cornerRadius = listMode ? 10.0 : 14.0;
    [self layoutContents];
}

/// 这个条目是不是一个 .app 包（只有 App 才标运行态）
- (BOOL)isAppBundle {
    NSString *path = self.item[@"path"];
    return [path.pathExtension.lowercaseString isEqualToString:@"app"];
}

- (void)setRunning:(BOOL)running {
    _runningDot.hidden = !(running && [self isAppBundle]);
}

- (NSString *)displayName {
    NSString *last = [self.item[@"path"] lastPathComponent];
    if (last.length == 0) { return self.item[@"path"]; }
    if ([last.pathExtension.lowercaseString isEqualToString:@"app"]) {
        return last.stringByDeletingPathExtension;
    }
    return last;
}

- (BOOL)isMissing { return [self.item[@"missing"] boolValue]; }
- (BOOL)isPinned { return [self.item[@"pinned"] boolValue]; }

- (NSString *)subtitleText {
    if ([self isMissing]) { return @"已丢失"; }
    if ([self isBrowsable]) { return @"文件夹"; }
    NSString *last = [self.item[@"path"] lastPathComponent];
    if ([last.pathExtension.lowercaseString isEqualToString:@"app"]) { return @"App"; }
    NSNumber *size = self.item[@"size"];
    if (size) {
        NSString *formatted = HubFormatByteCount(size.longLongValue);
        if (formatted.length > 0) { return formatted; }
    }
    NSString *ext = last.pathExtension;
    return ext.length > 0 ? ext.uppercaseString : @"";
}

- (void)applyMissingVisual {
    BOOL missing = [self isMissing];
    self.iconView.alphaValue = missing ? 0.4 : 1.0;
    self.label.textColor = missing ? HubTextSecondary() : HubTextPrimary();
    self.subLabel.textColor = HubTextSecondary();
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

    if (self.listMode) {
        // 列表行：图标在左，名称 + 副标题在右，垂直居中
        CGFloat side = 28.0;
        CGFloat iconX = 10.0;
        CGFloat iconY = round((h - side) / 2.0);
        self.iconView.frame = NSMakeRect(iconX, iconY, side, side);
        CGFloat textX = iconX + side + 10.0;
        CGFloat textW = w - textX - 10.0;
        self.label.alignment = NSTextAlignmentLeft;
        self.subLabel.alignment = NSTextAlignmentLeft;
        self.label.frame = NSMakeRect(textX, round(h / 2.0 + 1.0), textW, 16.0);
        self.subLabel.frame = NSMakeRect(textX, round(h / 2.0 - 13.0), textW, 12.0);
        CGFloat dot = 7.0;
        self.runningDot.frame = NSMakeRect(iconX + side - dot + 2.0, iconY + side - dot + 2.0, dot, dot);
        return;
    }

    CGFloat side = MIN(HubIconSide(), MAX(20.0, w - 12.0));
    CGFloat topPad = round(12.0 * MAX(0.8, scale));
    self.iconView.frame = NSMakeRect(round((w - side) / 2.0), h - topPad - side, side, side);

    CGFloat subH = round(12.0 * scale);
    CGFloat labelH = round(18.0 * scale);
    self.subLabel.frame = NSMakeRect(2.0, 4.0, w - 4.0, subH);
    self.label.frame = NSMakeRect(2.0, 4.0 + subH + 2.0, w - 4.0, labelH);
    self.label.alignment = NSTextAlignmentCenter;
    self.subLabel.alignment = NSTextAlignmentCenter;

    // 运行点贴图标右上角，略微探出图标边缘
    CGFloat dot = 7.0;
    self.runningDot.frame = NSMakeRect(round((w + side) / 2.0 - dot + 2.0), h - topPad - dot + 2.0, dot, dot);
}

- (void)applyIconScale {
    if (self.listMode) {
        if (fabs(self.label.font.pointSize - 12.0) > 0.05) {
            self.label.font = [NSFont systemFontOfSize:12.0 weight:NSFontWeightRegular];
        }
        if (fabs(self.subLabel.font.pointSize - 9.0) > 0.05) {
            self.subLabel.font = [NSFont systemFontOfSize:9.0 weight:NSFontWeightRegular];
        }
    } else {
        CGFloat fontSize = MAX(9.5, MIN(14.0, 11.5 * HubIconScale()));
        if (fabs(self.label.font.pointSize - fontSize) > 0.05) {
            self.label.font = [NSFont systemFontOfSize:fontSize weight:NSFontWeightRegular];
        }
        CGFloat subSize = MAX(8.0, MIN(10.0, 8.5 * HubIconScale()));
        if (fabs(self.subLabel.font.pointSize - subSize) > 0.05) {
            self.subLabel.font = [NSFont systemFontOfSize:subSize weight:NSFontWeightRegular];
        }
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

- (void)setSelected:(BOOL)selected {
    if (_selected == selected) { return; }
    _selected = selected;
    [self applyHoverVisualAnimated:YES];
}

- (void)applyHoverVisualAnimated:(BOOL)animated {
    CGFloat scale = 1.0;
    if (_dropTarget) { scale = 1.06; }
    else if (_selected || _hovered) { scale = 1.03; }

    NSColor *background;
    NSColor *borderColor;
    CGFloat borderWidth = 0.0;
    if (_dropTarget) {
        background = [HubAccentTeal() colorWithAlphaComponent:0.14];
        borderColor = [HubAccentTeal() colorWithAlphaComponent:0.80];
        borderWidth = 1.2;
    }
    else if (_selected) {
        background = HubItemSelectedFill();
        borderColor = [HubAccentTeal() colorWithAlphaComponent:0.55];
        borderWidth = 1.0;
    }
    else if (_hovered) {
        background = HubItemHoverColor();
        borderColor = [NSColor clearColor];
    }
    else {
        background = HubItemCardColor();
        borderColor = HubItemCardStroke();
    }

    [CATransaction begin];
    [CATransaction setAnimationDuration:animated ? (_hovered || _dropTarget || _selected ? 0.09 : 0.12) : 0.0];
    [CATransaction setAnimationTimingFunction:[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut]];
    self.layer.transform = CATransform3DMakeScale(scale, scale, 1.0);
    self.layer.backgroundColor = background.CGColor;
    self.layer.borderWidth = borderWidth;
    self.layer.borderColor = borderColor.CGColor;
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
    [self.controller selectItemWithID:self.item[@"id"]];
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

    // 手动排序的引用型分类：网格内悬停即换位；落到网格外再回退为文件拖出
    if ([self.controller canReorderCurrentWorkspace]) {
        HubItemView *target = [self.controller itemViewAtWindowPoint:event.locationInWindow];
        if (target && target != self) {
            [self.controller reorderItemView:self toItemView:target];
        }
        return;
    }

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
    BOOL missing = [self isMissing];
    NSMutableArray<HubContextMenuItem *> *items = [NSMutableArray array];
    __weak HubItemView *weakSelf = self;

    if (!missing) {
        [items addObject:[HubContextMenuItem itemWithTitle:@"打开"
                                                    symbol:@"arrow.up.forward.app"
                                                   handler:^{ [weakSelf openDefault:nil]; }]];

        if ([self isBrowsable]) {
            [items addObject:[HubContextMenuItem itemWithTitle:@"在面板中浏览"
                                                        symbol:@"square.grid.2x2"
                                                       handler:^{ [weakSelf browseInPanel:nil]; }]];
        }

        [items addObject:[HubContextMenuItem itemWithTitle:@"在访达中显示"
                                                    symbol:@"folder"
                                                   handler:^{ [weakSelf revealInFinder:nil]; }]];

        [items addObject:[HubContextMenuItem itemWithTitle:@"快速预览"
                                                    symbol:@"eye"
                                                   handler:^{ [weakSelf previewItem:nil]; }]];

        [items addObject:[HubContextMenuItem separatorItem]];
    }

    if (browsing) {
        NSString *name = Store.shared.currentWorkspace[@"name"] ?: @"工作空间";
        [items addObject:[HubContextMenuItem itemWithTitle:[NSString stringWithFormat:@"添加到「%@」", name]
                                                    symbol:@"folder.badge.plus"
                                                   handler:^{ [weakSelf addToWorkspace:nil]; }]];
    } else {
        if (!missing) {
            BOOL pinned = [self isPinned];
            [items addObject:[HubContextMenuItem itemWithTitle:(pinned ? @"取消置顶" : @"置顶")
                                                        symbol:(pinned ? @"pin.slash" : @"pin")
                                                       handler:^{ [weakSelf togglePin:nil]; }]];

            [items addObject:[HubContextMenuItem itemWithTitle:@"隐藏条目"
                                                        symbol:@"eye.slash"
                                                       handler:^{ [weakSelf hideItem:nil]; }]];

            UInt32 hkCode = [Store.shared hotKeyCodeForItemID:self.item[@"id"]];
            UInt32 hkMods = [Store.shared hotKeyModifiersForItemID:self.item[@"id"]];
            BOOL hkBound = (hkCode != 0 && hkMods != 0);
            NSString *hkTitle = hkBound ? @"修改快捷键" : @"绑定快捷键…";
            NSString *hkDetail = hkBound ? HubHotKeyDisplayString(hkCode, hkMods) : nil;
            [items addObject:[HubContextMenuItem itemWithTitle:hkTitle
                                                        symbol:@"keyboard"
                                                        detail:hkDetail
                                                   destructive:NO
                                                       handler:^{ [weakSelf bindHotKey:nil]; }]];
            if (hkBound) {
                [items addObject:[HubContextMenuItem itemWithTitle:@"清除快捷键"
                                                            symbol:@"xmark.circle"
                                                           handler:^{ [weakSelf clearHotKey:nil]; }]];
            }
        }
        [items addObject:[HubContextMenuItem itemWithTitle:@"从工作空间移除"
                                                    symbol:@"minus.circle"
                                                   handler:^{ [weakSelf removeFromWorkspace:nil]; }]];
    }

    if (!missing) {
        [items addObject:[HubContextMenuItem itemWithTitle:@"拷贝文件"
                                                    symbol:@"doc.on.doc"
                                                   handler:^{ [weakSelf copyFile:nil]; }]];
    }

    [items addObject:[HubContextMenuItem itemWithTitle:@"拷贝路径"
                                                symbol:@"link"
                                               handler:^{ [weakSelf copyPath:nil]; }]];

    if (!missing) {
        [items addObject:[HubContextMenuItem itemWithTitle:@"移到废纸篓"
                                                    symbol:@"trash"
                                                    detail:nil
                                               destructive:YES
                                                   handler:^{ [weakSelf moveToTrash:nil]; }]];
    }

    NSPoint mouse = [NSEvent mouseLocation];
    [HubContextMenu popUpItems:items
                        header:[self displayName]
                        detail:self.item[@"path"]
                 atScreenPoint:NSMakePoint(mouse.x + 4.0, mouse.y - 2.0)];
}

- (void)togglePin:(id)sender {
    [self.controller togglePinItem:self.item];
}

- (void)hideItem:(id)sender {
    [self.controller hideItem:self.item];
}

- (void)bindHotKey:(id)sender {
    [self.controller bindHotKeyForItem:self.item];
}

- (void)clearHotKey:(id)sender {
    [self.controller clearHotKeyForItem:self.item];
}

- (void)copyFile:(id)sender {
    [self.controller copyFileToPasteboard:self.item];
}

- (void)previewItem:(id)sender {
    [self.controller previewItem:self.item];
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

