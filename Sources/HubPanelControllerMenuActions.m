// 由 Sources/HubPanelController.m 拆出（期 2，2026-11-25）。逻辑逐行搬运，仅换文件。

#import "HubPanelControllerInternal.h"

static NSString *HubMenuItemDisplayName(NSDictionary *item) {
    NSString *path = item[@"path"];
    if (![path isKindOfClass:[NSString class]]) { return @""; }
    NSString *last = [path lastPathComponent];
    if (last.length == 0) { return path; }
    if ([last.pathExtension.lowercaseString isEqualToString:@"app"]) {
        last = last.stringByDeletingPathExtension;
    }
    return last;
}

@implementation HubPanelController (MenuActions)

#pragma mark 新建分类菜单

- (void)addMenuTapped:(NSButton *)sender {
    NSMenu *menu = [self addMenu];
    [menu popUpMenuPositioningItem:nil
                        atLocation:NSMakePoint(0, NSHeight(sender.bounds) + 6.0)
                            inView:sender];
}

- (NSMenu *)addMenu {
    NSMenu *menu = [[NSMenu alloc] init];

    NSMenuItem *folder = [[NSMenuItem alloc] initWithTitle:@"用现有文件夹新建分类…"
                                                    action:@selector(newFolderWorkspaceAction:)
                                             keyEquivalent:@""];
    folder.target = self;
    [menu addItem:folder];

    NSMenuItem *empty = [[NSMenuItem alloc] initWithTitle:@"新建空分类…"
                                                   action:@selector(newWorkspaceTapped:)
                                            keyEquivalent:@""];
    empty.target = self;
    [menu addItem:empty];

    [menu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *files = [[NSMenuItem alloc] initWithTitle:@"添加文件或文件夹到当前分类…"
                                                   action:@selector(addFilesAction:)
                                            keyEquivalent:@""];
    files.target = self;
    [menu addItem:files];

    return menu;
}

/// 选一个现有文件夹 → 直接变成一个分类标签，网格展示它的内容
- (void)addFilesAction:(id)sender {
    if (self.onAddRequest) { self.onAddRequest(); }
}

- (void)renameWorkspaceFromMenu:(NSMenuItem *)sender {
    NSInteger index = sender.tag;
    if (index < 0 || index >= (NSInteger)Store.shared.workspaces.count) { return; }
    NSString *currentName = Store.shared.workspaces[index][@"name"] ?: @"";
    NSString *name = [self promptNameWithTitle:@"重命名工作空间" defaultName:currentName hint:@"只改显示名，不影响里面的条目。"];
    if (name.length == 0) { return; }
    [Store.shared renameWorkspaceAtIndex:index toName:name];
    if (self.onWorkspaceChange) { self.onWorkspaceChange(Store.shared.currentIndex); }
    [self refresh];
}

- (void)addFilesToWorkspaceFromMenu:(NSMenuItem *)sender {
    NSInteger index = sender.tag;
    if (index >= 0 && index < (NSInteger)Store.shared.workspaces.count) {
        Store.shared.currentIndex = index;
        [Store.shared save];
    }
    if (self.onAddRequest) { self.onAddRequest(); }
}

- (void)deleteWorkspaceFromMenu:(NSMenuItem *)sender {
    NSInteger index = sender.tag;
    if (index < 0 || index >= (NSInteger)Store.shared.workspaces.count) { return; }
    if (Store.shared.workspaces.count <= 1) {
        NSBeep();
        return;
    }
    NSString *name = Store.shared.workspaces[index][@"name"] ?: @"";
    NSAlert *alert = [[NSAlert alloc] init];
    alert.messageText = [NSString stringWithFormat:@"删除工作空间「%@」？", name];
    alert.informativeText = @"只删除这个分类里的快捷方式，磁盘上的文件不受影响。";
    [alert addButtonWithTitle:@"删除"];
    [alert addButtonWithTitle:@"取消"];
    [NSApp activateIgnoringOtherApps:YES];
    if ([alert runModal] != NSAlertFirstButtonReturn) { return; }

    if ([Store.shared removeWorkspaceAtIndex:index]) {
        _browsePath = nil;
        if (self.onWorkspaceChange) { self.onWorkspaceChange(Store.shared.currentIndex); }
        [self refresh];
    }
}

/// 模态输入名字；取消或空名字返回 nil
- (NSString *)promptNameWithTitle:(NSString *)title defaultName:(NSString *)defaultName hint:(NSString *)hint {
    NSAlert *alert = [[NSAlert alloc] init];
    alert.messageText = title;
    alert.informativeText = hint ?: @"";
    [alert addButtonWithTitle:@"确定"];
    [alert addButtonWithTitle:@"取消"];

    NSTextField *field = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 240, 24)];
    field.stringValue = defaultName ?: @"";
    field.font = [NSFont systemFontOfSize:13.0];
    alert.accessoryView = field;

    [NSApp activateIgnoringOtherApps:YES];
    [alert.window makeFirstResponder:field];
    NSModalResponse response = [alert runModal];
    if (response != NSAlertFirstButtonReturn) { return nil; }

    NSString *name = [field.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return name.length > 0 ? name : nil;
}

#pragma mark 图标大小滑轨

- (void)sizeSliderChanged:(NSSlider *)sender {
    Store.shared.iconScale = sender.doubleValue;
    if (_panel.isVisible) {
        // 只重排现有格子：重建视图会重新取 43 个图标，改窗口尺寸会让头部从光标下跑掉，
        // 两者都会让滑轨「拖不动 / 一跳一跳」，所以这里两样都不做。
        [_grid reflowWithWidth:_scroll.contentSize.width];
        if (_scroll.contentView.bounds.origin.y > _grid.frame.size.height) {
            [_scroll.contentView scrollToPoint:NSMakePoint(0.0, 0.0)];
            [_scroll reflectScrolledClipView:_scroll.contentView];
        }
        [self scheduleSizeCommit];
    } else {
        [self refresh];
    }
    [self scheduleStoreSave];
}

/// 松手约 0.45s 后，再让面板长到能装下当前图标
- (void)scheduleSizeCommit {
    [_sizeCommitTimer invalidate];
    _sizeCommitTimer = [NSTimer scheduledTimerWithTimeInterval:0.45 repeats:NO block:^(NSTimer *timer) {
        HubPanelController *strongSelf = self;
        if (!strongSelf) { return; }
        if (!strongSelf->_panel.isVisible) { [strongSelf refresh]; return; }
        [strongSelf animateToContentSize];
    }];
}

- (void)scheduleStoreSave {
    [_frameTimer invalidate];
    _frameTimer = [NSTimer scheduledTimerWithTimeInterval:0.4 repeats:NO block:^(NSTimer *timer) {
        [Store.shared save];
    }];
}

#pragma mark 路径条

- (void)backTapped:(id)sender {
    BOOL option = ([NSEvent modifierFlags] & NSEventModifierFlagOption) != 0;
    if (option) { [self exitBrowseToWorkspace]; }
    else { [self goUpOneLevel]; }
}

- (void)bookmarkTapped:(id)sender {
    if (![self isBrowsing]) { return; }
    [Store.shared addURLs:@[[NSURL fileURLWithPath:_browsePath]] toIndex:Store.shared.currentIndex];
    [self refresh];
    [self flashBadgeText:[NSString stringWithFormat:@"已加入「%@」", Store.shared.currentWorkspace[@"name"] ?: @"工作空间"]];
}

#pragma mark 排序与失效清理

- (void)sortMenuTapped:(NSButton *)sender {
    NSMenu *menu = [self sortMenu];
    [menu popUpMenuPositioningItem:nil
                        atLocation:NSMakePoint(0, NSHeight(sender.bounds) + 6.0)
                            inView:sender];
}

- (NSMenu *)sortMenu {
    NSMenu *menu = [[NSMenu alloc] init];
    NSArray<NSString *> *titles = @[@"手动顺序", @"名称", @"日期", @"类型", @"大小", @"最近使用"];
    HubSortMode current = Store.shared.sortMode;
    for (NSInteger i = HubSortManual; i <= HubSortRecent; i++) {
        NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:titles[i]
                                                      action:@selector(sortModeSelected:)
                                               keyEquivalent:@""];
        item.target = self;
        item.tag = i;
        item.state = (i == current) ? NSControlStateValueOn : NSControlStateValueOff;
        [menu addItem:item];
    }

    [menu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *clean = [[NSMenuItem alloc] initWithTitle:@"清理失效条目"
                                                  action:@selector(cleanMissingItems:)
                                           keyEquivalent:@""];
    clean.target = self;
    clean.enabled = [self hasMissingItems];
    [menu addItem:clean];

    NSMenuItem *dup = [[NSMenuItem alloc] initWithTitle:@"清理重复条目"
                                                action:@selector(cleanDuplicateItems:)
                                         keyEquivalent:@""];
    dup.target = self;
    dup.enabled = [self hasDuplicateItems];
    [menu addItem:dup];

    NSArray<NSDictionary *> *hidden = [Store.shared hiddenItemsInCurrent];
    if (hidden.count > 0) {
        [menu addItem:[NSMenuItem separatorItem]];
        NSMenuItem *manage = [[NSMenuItem alloc] initWithTitle:@"管理隐藏条目" action:nil keyEquivalent:@""];
        manage.submenu = [self hiddenItemsMenu];
        [menu addItem:manage];
    }
    return menu;
}

- (NSMenu *)hiddenItemsMenu {
    NSMenu *menu = [[NSMenu alloc] init];
    for (NSDictionary *item in [Store.shared hiddenItemsInCurrent]) {
        NSString *identifier = item[@"id"];
        if (![identifier isKindOfClass:[NSString class]] || identifier.length == 0) { continue; }
        NSString *title = HubMenuItemDisplayName(item);
        NSMenuItem *mi = [[NSMenuItem alloc] initWithTitle:[NSString stringWithFormat:@"恢复 %@", title]
                                                  action:@selector(unhideSelected:)
                                           keyEquivalent:@""];
        mi.target = self;
        mi.representedObject = identifier;
        [menu addItem:mi];
    }
    return menu;
}

- (void)unhideSelected:(NSMenuItem *)sender {
    NSString *identifier = [sender.representedObject isKindOfClass:[NSString class]] ? sender.representedObject : nil;
    if (identifier.length == 0) { return; }
    [Store.shared unhideItemWithID:identifier];
    [self reloadContentSync];
    [self layoutForCurrentSize];
}

- (void)sortModeSelected:(NSMenuItem *)sender {
    HubSortMode mode = (HubSortMode)sender.tag;
    Store.shared.sortMode = mode;
    [Store.shared save];
    [self reloadContentSync];
    [self layoutForCurrentSize];
}

- (BOOL)hasMissingItems {
    for (NSDictionary *item in [self currentDisplayItems]) {
        if ([item[@"missing"] boolValue]) { return YES; }
    }
    return NO;
}

- (void)cleanMissingItems:(id)sender {
    NSInteger removed = [Store.shared cleanMissingItems];
    [self reloadContentSync];
    [self layoutForCurrentSize];
    if (removed > 0) {
        [self flashBadgeText:[NSString stringWithFormat:@"已清理 %ld 个失效条目", (long)removed]];
    }
}

- (BOOL)hasDuplicateItems {
    return [Store.shared duplicateItemIDsInCurrent].count > 0;
}

- (void)cleanDuplicateItems:(id)sender {
    NSInteger removed = [Store.shared removeDuplicateItemsInCurrent];
    [self reloadContentSync];
    [self layoutForCurrentSize];
    if (removed > 0) {
        [self flashBadgeText:[NSString stringWithFormat:@"已清理 %ld 个重复条目", (long)removed]];
    }
}

#pragma mark 视图切换

- (void)refreshViewToggleIcon {
    BOOL list = Store.shared.listViewEnabled;
    NSString *name = list ? @"square.grid.2x2" : @"list.bullet";
    NSImage *img = [NSImage imageWithSystemSymbolName:name accessibilityDescription:nil];
    img = [img imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:12.0 weight:NSFontWeightSemibold]];
    _viewToggleButton.image = img;
}

- (void)viewToggleTapped:(NSButton *)sender {
    Store.shared.listViewEnabled = !Store.shared.listViewEnabled;
    [self refreshViewToggleIcon];
    [self reloadContentSync];
}

@end
