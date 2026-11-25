// 由 Sources/HubPanelController.m 拆出（期 2，2026-11-25）。逻辑逐行搬运，仅换文件。

#import "HubPanelControllerInternal.h"

@implementation HubPanelController (Content)

- (void)tabTapped:(HubTabButton *)sender {
    HubLog(@"tab tapped %ld", (long)sender.tag);
    NSInteger index = sender.tag;
    if (index < 0 || index == Store.shared.currentIndex) { return; }
    Store.shared.currentIndex = index;
    [Store.shared save];
    if (self.onWorkspaceChange) { self.onWorkspaceChange(index); }
    [self refresh];
}

- (void)addTapped:(id)sender {
    if (self.onAddRequest) { self.onAddRequest(); }
}

#pragma mark 内容来源（工作空间层 / 目录浏览层）

/// 当前真正在展示的目录：浏览层优先；没有浏览层时，若这个分类绑定了文件夹就用它
- (NSString *)effectiveDirectory {
    if ([self isBrowsing]) { return _browsePath; }
    NSString *folder = Store.shared.currentWorkspace[@"folder"];
    if ([folder isKindOfClass:[NSString class]] && folder.length > 0) { return folder; }
    return nil;
}

#pragma mark 跟随目录的实时刷新

/// 给当前展示的目录挂一个 vnode 监听：装/删 App 后网格自己更新，不用重开面板
- (void)refreshDirectoryWatcher {
    NSString *dir = [self effectiveDirectory];
    if (_dirWatcher && ((dir.length == 0 && _watchedDir.length == 0) || [dir isEqualToString:_watchedDir])) { return; }
    [self stopDirectoryWatcher];
    if (dir.length == 0) { return; }

    int fd = open(dir.fileSystemRepresentation, O_EVTONLY);
    if (fd < 0) { return; }
    dispatch_source_t source = dispatch_source_create(DISPATCH_SOURCE_TYPE_VNODE,
                                                     (uintptr_t)fd,
                                                     DISPATCH_VNODE_WRITE | DISPATCH_VNODE_DELETE | DISPATCH_VNODE_RENAME | DISPATCH_VNODE_EXTEND,
                                                     dispatch_get_main_queue());
    if (!source) { close(fd); return; }

    __weak typeof(self) weakSelf = self;
    dispatch_source_set_event_handler(source, ^{
        [weakSelf watchedDirectoryDidChange];
    });
    dispatch_source_set_cancel_handler(source, ^{
        close(fd);
    });
    dispatch_resume(source);
    _dirWatcher = source;
    _watchedDir = [dir copy];
}

- (void)stopDirectoryWatcher {
    [_watchCoalesceTimer invalidate];
    _watchCoalesceTimer = nil;
    if (_dirWatcher) {
        dispatch_source_cancel(_dirWatcher);
        _dirWatcher = nil;
    }
    _watchedDir = nil;
}

/// 一次安装/拷贝会连着触发好几个 vnode 事件，攒 0.3s 再刷新
- (void)watchedDirectoryDidChange {
    if (_watchCoalesceTimer) { return; }
    __weak typeof(self) weakSelf = self;
    _watchCoalesceTimer = [NSTimer scheduledTimerWithTimeInterval:0.3 repeats:NO block:^(NSTimer *timer) {
        [weakSelf reloadWatchedDirectory];
    }];
}

- (void)reloadWatchedDirectory {
    _watchCoalesceTimer = nil;
    if (!_panel.isVisible) { return; }
    NSArray<NSDictionary *> *items = [self currentDisplayItems];
    NSMutableArray *before = [NSMutableArray array];
    for (NSDictionary *item in _grid.items) { [before addObject:item[@"id"] ?: @""]; }
    NSMutableArray *after = [NSMutableArray array];
    for (NSDictionary *item in items) { [after addObject:item[@"id"] ?: @""]; }
    if ([before isEqualToArray:after]) { return; }

    HubLog(@"watched directory changed: %lu -> %lu items",
           (unsigned long)before.count, (unsigned long)after.count);
    _grid.items = items;
    [self layoutForCurrentSize];
    if (!_manualGeometry) { [self updatePanelSize]; }
    _emptyLabel.hidden = (items.count > 0);
    [self animateItemsIn];
}

/// 顶层返回工作空间条目（或绑定文件夹的内容）；浏览态返回目录内容
- (NSArray<NSDictionary *> *)currentDisplayItems {
    NSString *directory = [self effectiveDirectory];
    if (directory) {
        return [self itemsInDirectory:directory];
    }

    NSMutableArray *result = [NSMutableArray array];
    for (NSDictionary *item in Store.shared.currentItems) {
        NSString *path = item[@"path"];
        if (![path isKindOfClass:[NSString class]] || path.length == 0) { continue; }
        BOOL exists = [[NSFileManager defaultManager] fileExistsAtPath:path];
        [result addObject:@{
            @"id": item[@"id"] ?: path,
            @"path": path,
            @"mode": @"workspace",
            @"isDir": @(HubPathIsBrowsableDirectory(path)),
            @"missing": @(!exists)
        }];
    }
    return result;
}

- (NSArray<NSDictionary *> *)itemsInDirectory:(NSString *)directory {
    NSFileManager *fileManager = [NSFileManager defaultManager];
    NSArray<NSString *> *names = [fileManager contentsOfDirectoryAtPath:directory error:NULL];
    if (![names isKindOfClass:[NSArray class]]) { return @[]; }

    NSMutableArray<NSString *> *folders = [NSMutableArray array];
    NSMutableArray<NSString *> *files = [NSMutableArray array];
    for (NSString *name in names) {
        if (name.length == 0 || [name hasPrefix:@"."]) { continue; }
        NSString *full = [directory stringByAppendingPathComponent:name];
        if (HubPathIsBrowsableDirectory(full)) { [folders addObject:full]; }
        else { [files addObject:full]; }
    }
    [folders sortUsingSelector:@selector(localizedStandardCompare:)];
    [files sortUsingSelector:@selector(localizedStandardCompare:)];

    NSMutableArray *result = [NSMutableArray array];
    for (NSString *path in folders) {
        [result addObject:@{ @"id": path, @"path": path, @"mode": @"browse", @"isDir": @YES, @"missing": @NO }];
    }
    for (NSString *path in files) {
        [result addObject:@{ @"id": path, @"path": path, @"mode": @"browse", @"isDir": @NO, @"missing": @NO }];
    }
    // 极端目录（几万项）只展示前 3000 个，避免一次性建几千个视图卡住面板
    if (result.count > 3000) { [result removeObjectsInRange:NSMakeRange(3000, result.count - 3000)]; }
    return result;
}

- (void)updatePathBar {
    BOOL browsing = [self isBrowsing];
    _pathBar.hidden = !browsing;
    if (browsing) {
        _pathLabel.stringValue = HubDisplayPath(_browsePath);
        _backButton.toolTip = @"返回上一级（⌫）";
    }
}

/// 分类绑定的文件夹（有才是文件夹型分类）
- (NSString *)workspaceRootFolder {
    NSString *folder = Store.shared.currentWorkspace[@"folder"];
    if ([folder isKindOfClass:[NSString class]] && folder.length > 0) { return folder; }
    return nil;
}

- (void)applyContentChange {
    if (_panel.isVisible) {
        [self transitionToNewContent];
    } else {
        [self refresh];
    }
}

- (void)enterDirectory:(NSString *)path {
    if (!HubPathIsBrowsableDirectory(path)) { return; }
    // 进到的正是这个分类自己的根目录时，等于回到顶层
    NSString *root = [self workspaceRootFolder];
    if (root.length > 0 && [path isEqualToString:root]) {
        _browsePath = nil;
        [self applyContentChange];
        return;
    }
    _browsePath = [path copy];
    HubLog(@"enter %@", _browsePath);
    [self applyContentChange];
}

- (NSImage *)chevronImage {
    NSImage *image = [NSImage imageWithSystemSymbolName:@"chevron.left" accessibilityDescription:@"返回"];
    image = [image imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:11.0 weight:NSFontWeightSemibold]];
    return image;
}

- (NSImage *)starImage {
    NSImage *image = [NSImage imageWithSystemSymbolName:@"plus.square.on.square" accessibilityDescription:@"加入工作空间"];
    image = [image imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:11.0 weight:NSFontWeightSemibold]];
    return image;
}

#pragma mark HubPanelActions

#pragma mark 工作空间增删

@end
