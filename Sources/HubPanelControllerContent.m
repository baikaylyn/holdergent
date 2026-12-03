// 由 Sources/HubPanelController.m 拆出（期 2，2026-11-25）。逻辑逐行搬运，仅换文件。

#import "HubPanelControllerInternal.h"

@implementation HubPanelController (Content)

- (void)tabTapped:(HubTabButton *)sender {
    HubLog(@"tab tapped %ld", (long)sender.tag);
    NSInteger index = sender.tag;
    if (index < 0 || index == Store.shared.currentIndex) { return; }
    Store.shared.currentIndex = index;
    [Store.shared save];
    [self resetSearch];
    if (self.onWorkspaceChange) { self.onWorkspaceChange(index); }
    [self refresh];
}

/// 页签栏滚轮 / 滑动：切到上一个 / 下一个分类（边界钳制，不循环）
- (void)tabBarDidScrollDelta:(NSInteger)delta {
    NSArray<NSMutableDictionary *> *workspaces = Store.shared.workspaces;
    if (workspaces.count <= 1) { return; }
    NSInteger next = Store.shared.currentIndex + delta;
    next = MIN(MAX(0, next), (NSInteger)workspaces.count - 1);
    if (next == Store.shared.currentIndex) { return; }
    Store.shared.currentIndex = next;
    [Store.shared save];
    [self resetSearch];
    if (self.onWorkspaceChange) { self.onWorkspaceChange(next); }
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
    _grid.items = [self sortedItemsFromItems:[self filteredItemsFromItems:items]];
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
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSDictionary *item in Store.shared.currentItems) {
        NSString *path = item[@"path"];
        if (![path isKindOfClass:[NSString class]] || path.length == 0) { continue; }
        BOOL exists = [fm fileExistsAtPath:path];
        NSDictionary *attrs = exists ? [fm attributesOfItemAtPath:path error:NULL] : nil;
        NSMutableDictionary *entry = [NSMutableDictionary dictionary];
        entry[@"id"] = item[@"id"] ?: path;
        entry[@"path"] = path;
        entry[@"mode"] = @"workspace";
        entry[@"isDir"] = @(HubPathIsBrowsableDirectory(path));
        entry[@"missing"] = @(!exists);
        entry[@"pinned"] = item[@"pinned"] ?: @NO;
        entry[@"hidden"] = item[@"hidden"] ?: @NO;
        if (item[@"addedAt"]) { entry[@"addedAt"] = item[@"addedAt"]; }
        if (item[@"lastOpened"]) { entry[@"lastOpened"] = item[@"lastOpened"]; }
        if (attrs[NSFileSize]) { entry[@"size"] = attrs[NSFileSize]; }
        if (attrs[NSFileModificationDate]) {
            entry[@"modifiedAt"] = @([attrs[NSFileModificationDate] timeIntervalSince1970]);
        }
        [result addObject:entry];
    }
    return result;
}

/// 条目显示名：去路径、.app 去掉扩展名（与 HubItemView.displayName 口径一致）
static NSString *HubItemDisplayName(NSDictionary *item) {
    NSString *path = item[@"path"];
    if (![path isKindOfClass:[NSString class]]) { return @""; }
    NSString *last = [path lastPathComponent];
    if (last.length == 0) { return path; }
    if ([last.pathExtension.lowercaseString isEqualToString:@"app"]) {
        last = last.stringByDeletingPathExtension;
    }
    return last;
}

/// 排序用时间：引用型优先入库时间，缺省用文件修改时间
static double HubItemSortTime(NSDictionary *item) {
    NSNumber *added = item[@"addedAt"];
    if (added) { return added.doubleValue; }
    NSNumber *mod = item[@"modifiedAt"];
    if (mod) { return mod.doubleValue; }
    return 0;
}

/// 最近使用排序时间：优先条目打开时间，其次按路径记录的最近打开（目录型分类），回退入库 / 修改时间
static double HubItemRecentTime(NSDictionary *item) {
    NSNumber *opened = item[@"lastOpened"];
    if (opened) { return opened.doubleValue; }
    NSString *path = item[@"path"];
    double recent = [Store.shared recentOpenedTimeForPath:path];
    if (recent > 0) { return recent; }
    return HubItemSortTime(item);
}

static NSString *HubItemExt(NSDictionary *item) {
    NSString *last = [item[@"path"] lastPathComponent];
    NSString *ext = last.pathExtension.lowercaseString;
    return ext ?: @"";
}

/// 按搜索词（名称小写包含）过滤；同时剔除被隐藏的条目；搜索词为空时也剔除隐藏项
- (NSArray<NSDictionary *> *)filteredItemsFromItems:(NSArray<NSDictionary *> *)items {
    NSPredicate *visible = [NSPredicate predicateWithBlock:^BOOL(NSDictionary *item, NSDictionary *bindings) {
        return ![item[@"hidden"] boolValue];
    }];
    NSArray *base = [items filteredArrayUsingPredicate:visible];
    if (_searchText.length == 0) { return base; }
    NSString *key = _searchText.lowercaseString;
    NSMutableArray<NSDictionary *> *result = [NSMutableArray array];
    for (NSDictionary *item in base) {
        NSString *name = HubItemDisplayName(item);
        if ([name.lowercaseString containsString:key]) { [result addObject:item]; }
    }
    return result;
}

/// 置顶在前、失效沉底，组内按当前排序方式排列；手动排序保持数组原序
- (NSArray<NSDictionary *> *)sortedItemsFromItems:(NSArray<NSDictionary *> *)items {
    if (items.count <= 1) { return items; }
    NSMutableArray *pinned = [NSMutableArray array];
    NSMutableArray *normal = [NSMutableArray array];
    NSMutableArray *missing = [NSMutableArray array];
    for (NSDictionary *item in items) {
        if ([item[@"missing"] boolValue]) { [missing addObject:item]; }
        else if ([item[@"pinned"] boolValue]) { [pinned addObject:item]; }
        else { [normal addObject:item]; }
    }
    HubSortMode mode = Store.shared.sortMode;
    if (mode != HubSortManual) {
        NSComparator cmp = ^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
            return [self compareItem:a with:b mode:mode];
        };
        [pinned sortUsingComparator:cmp];
        [normal sortUsingComparator:cmp];
    }
    [missing sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [HubItemDisplayName(a) localizedStandardCompare:HubItemDisplayName(b)];
    }];
    NSMutableArray *result = [NSMutableArray array];
    [result addObjectsFromArray:pinned];
    [result addObjectsFromArray:normal];
    [result addObjectsFromArray:missing];
    return result;
}

- (NSComparisonResult)compareItem:(NSDictionary *)a with:(NSDictionary *)b mode:(HubSortMode)mode {
    switch (mode) {
        case HubSortName:
            return [HubItemDisplayName(a) localizedStandardCompare:HubItemDisplayName(b)];
        case HubSortDate: {
            double ta = HubItemSortTime(a), tb = HubItemSortTime(b);
            if (ta < tb) { return NSOrderedDescending; }
            if (ta > tb) { return NSOrderedAscending; }
            break;
        }
        case HubSortRecent: {
            double ta = HubItemRecentTime(a), tb = HubItemRecentTime(b);
            if (ta < tb) { return NSOrderedDescending; }
            if (ta > tb) { return NSOrderedAscending; }
            break;
        }
        case HubSortType: {
            BOOL da = [a[@"isDir"] boolValue], db = [b[@"isDir"] boolValue];
            if (da != db) { return da ? NSOrderedAscending : NSOrderedDescending; }
            NSComparisonResult r = [HubItemExt(a) localizedStandardCompare:HubItemExt(b)];
            if (r != NSOrderedSame) { return r; }
            return [HubItemDisplayName(a) localizedStandardCompare:HubItemDisplayName(b)];
        }
        case HubSortSize: {
            long long sa = [a[@"size"] longLongValue], sb = [b[@"size"] longLongValue];
            if (sa < sb) { return NSOrderedDescending; }
            if (sa > sb) { return NSOrderedAscending; }
            break;
        }
        case HubSortManual:
        default:
            break;
    }
    return [HubItemDisplayName(a) localizedStandardCompare:HubItemDisplayName(b)];
}

/// 搜索框输入：实时过滤当前分类，重置键盘选中项
- (void)searchFieldChanged:(NSSearchField *)sender {
    _searchText = sender.stringValue.copy;
    if (_searchText.length == 0) { _searchText = nil; }
    _selectedIndex = -1;
    if (!_panel.isVisible) { return; }
    [self reloadContentSync];
    if (!_manualGeometry) { [self updatePanelSize]; }
    [self layoutForCurrentSize];
    _emptyLabel.hidden = (_grid.items.count > 0);
}

/// 清空搜索词与选中项（切换分类 / 退出浏览时调用）
- (void)resetSearch {
    _searchText = nil;
    _searchField.stringValue = @"";
    _selectedIndex = -1;
}

/// 搜索框聚焦：描边转强调色；失焦回到中性细边
- (void)controlTextDidBeginEditing:(NSNotification *)obj {
    if (obj.object != _searchField) { return; }
    _searchField.layer.borderColor = [HubAccentTeal() colorWithAlphaComponent:0.55].CGColor;
}

- (void)controlTextDidEndEditing:(NSNotification *)obj {
    if (obj.object != _searchField) { return; }
    _searchField.layer.borderColor = [NSColor colorWithWhite:1.0 alpha:0.10].CGColor;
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
        NSMutableDictionary *entry = [NSMutableDictionary dictionary];
        entry[@"id"] = path;
        entry[@"path"] = path;
        entry[@"mode"] = @"browse";
        entry[@"isDir"] = @YES;
        entry[@"missing"] = @NO;
        [self applyFileMeta:entry toPath:path];
        [result addObject:entry];
    }
    for (NSString *path in files) {
        NSMutableDictionary *entry = [NSMutableDictionary dictionary];
        entry[@"id"] = path;
        entry[@"path"] = path;
        entry[@"mode"] = @"browse";
        entry[@"isDir"] = @NO;
        entry[@"missing"] = @NO;
        [self applyFileMeta:entry toPath:path];
        [result addObject:entry];
    }
    // 极端目录（几万项）只展示前 3000 个，避免一次性建几千个视图卡住面板
    if (result.count > 3000) { [result removeObjectsInRange:NSMakeRange(3000, result.count - 3000)]; }
    return result;
}

/// 把文件大小、修改时间写进条目字典（读不到就留空，不影响展示）
- (void)applyFileMeta:(NSMutableDictionary *)entry toPath:(NSString *)path {
    NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:NULL];
    if (!attrs) { return; }
    if (attrs[NSFileSize]) { entry[@"size"] = attrs[NSFileSize]; }
    if (attrs[NSFileModificationDate]) {
        entry[@"modifiedAt"] = @([attrs[NSFileModificationDate] timeIntervalSince1970]);
    }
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

#pragma mark 运行态指示

/// 正在运行的 .app 包路径集合（按 bundleURL 全路径匹配）
- (NSSet<NSString *> *)runningAppPaths {
    NSMutableSet<NSString *> *paths = [NSMutableSet set];
    for (NSRunningApplication *app in [[NSWorkspace sharedWorkspace] runningApplications]) {
        NSString *path = app.bundleURL.path;
        if (path.length > 0) { [paths addObject:path]; }
    }
    return paths;
}

/// 刷新每个格子的运行指示点，不重建网格
- (void)updateRunningIndicators {
    NSSet<NSString *> *running = [self runningAppPaths];
    for (NSView *view in _grid.subviews) {
        if (![view isKindOfClass:[HubItemView class]]) { continue; }
        HubItemView *itemView = (HubItemView *)view;
        [itemView setRunning:[running containsObject:itemView.item[@"path"]]];
    }
}

#pragma mark HubPanelActions

#pragma mark 工作空间增删

@end
