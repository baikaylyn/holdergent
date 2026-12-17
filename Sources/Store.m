// 由 Sources/HolderGent.m 拆出（期 2，2026-11-25）。逻辑逐行搬运，仅换文件。

#import "Store.h"
#import "HGCommon.h"


@implementation Store

+ (instancetype)shared {
    static Store *shared = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        shared = [[Store alloc] init];
    });
    return shared;
}

- (instancetype)init {
    return [self initWithStorePath:nil];
}

- (instancetype)initWithStorePath:(NSString *)path {
    self = [super init];
    if (self) {
        _storePathOverride = [path copy];
        _workspaces = [NSMutableArray array];
        _currentIndex = 0;
        _middleClickEnabled = YES;
        _requiresOption = NO;
        _hotKeyCode = (UInt32)kVK_DownArrow;
        _hotKeyModifiers = (UInt32)(cmdKey | optionKey);
        _doubleTapOptionEnabled = YES;
        _leftHandleEnabled = YES;
        _cornerHandleEnabled = YES;
        _cornerActivationMode = 0;
        _hotCornerEnabled = YES;
        _handleScale = 1.0;
        _iconScale = 1.0;
        _recentOpens = [NSMutableDictionary dictionary];
        [self load];
    }
    return self;
}

- (NSString *)storePath {
    if (_storePathOverride.length > 0) {
        NSString *dir = [_storePathOverride stringByDeletingLastPathComponent];
        [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
        return _storePathOverride;
    }
    NSString *base = [NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES) firstObject];
    NSString *dir = [base stringByAppendingPathComponent:@"HolderGent"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
    return [dir stringByAppendingPathComponent:@"store.json"];
}

- (void)load {
    NSData *data = [NSData dataWithContentsOfFile:[self storePath]];
    if (!data) {
        _workspaces = [[self class] defaultWorkspaces];
        return;
    }
    NSDictionary *root = [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingMutableContainers error:NULL];
    if (![root isKindOfClass:[NSDictionary class]]) {
        _workspaces = [[self class] defaultWorkspaces];
        return;
    }
    NSArray *saved = root[@"workspaces"];
    if (![saved isKindOfClass:[NSArray class]] || saved.count == 0) {
        _workspaces = [[self class] defaultWorkspaces];
        return;
    }
    NSMutableArray *normalized = [NSMutableArray array];
    for (NSDictionary *entry in saved) {
        if (![entry isKindOfClass:[NSDictionary class]]) { continue; }
        NSMutableDictionary *workspace = [entry mutableCopy];
        NSArray *items = workspace[@"items"];
        workspace[@"items"] = [items isKindOfClass:[NSArray class]] ? [items mutableCopy] : [NSMutableArray array];
        if (![workspace[@"name"] isKindOfClass:[NSString class]]) { workspace[@"name"] = @"未命名"; }
        [normalized addObject:workspace];
    }
    _workspaces = normalized.count > 0 ? normalized : [[self class] defaultWorkspaces];
    _currentIndex = MIN(MAX(0, [root[@"currentIndex"] integerValue]), (NSInteger)_workspaces.count - 1);
    if (root[@"middleClickEnabled"]) {
        _middleClickEnabled = [root[@"middleClickEnabled"] boolValue];
    }
    if (root[@"requiresOption"]) {
        _requiresOption = [root[@"requiresOption"] boolValue];
    }
    _preferredWidth = [root[@"preferredWidth"] doubleValue];
    _preferredHeight = [root[@"preferredHeight"] doubleValue];
    if (root[@"hotKeyCode"]) {
        _hotKeyCode = [root[@"hotKeyCode"] unsignedIntValue];
    }
    if (root[@"hotKeyModifiers"]) {
        _hotKeyModifiers = [root[@"hotKeyModifiers"] unsignedIntValue];
    }
    if (root[@"doubleTapOptionEnabled"]) {
        _doubleTapOptionEnabled = [root[@"doubleTapOptionEnabled"] boolValue];
    }
    if (root[@"leftHandleEnabled"]) {
        _leftHandleEnabled = [root[@"leftHandleEnabled"] boolValue];
    }
    if (root[@"cornerHandleEnabled"]) {
        _cornerHandleEnabled = [root[@"cornerHandleEnabled"] boolValue];
    }
    if (root[@"cornerActivationMode"]) {
        NSInteger mode = [root[@"cornerActivationMode"] integerValue];
        _cornerActivationMode = (mode == 0 || mode == 1) ? mode : 0;
    }
    if (root[@"hotCornerEnabled"]) {
        _hotCornerEnabled = [root[@"hotCornerEnabled"] boolValue];
    }
    if (root[@"handleScale"]) {
        _handleScale = MAX(0.7, MIN(1.8, [root[@"handleScale"] doubleValue]));
    }
    if (root[@"iconScale"]) {
        _iconScale = MAX(0.65, MIN(1.6, [root[@"iconScale"] doubleValue]));
    }
    if (root[@"sortMode"]) {
        NSInteger mode = [root[@"sortMode"] integerValue];
        _sortMode = (mode >= HubSortManual && mode <= HubSortRecent) ? mode : HubSortManual;
    }
    if (root[@"listViewEnabled"]) {
        _listViewEnabled = [root[@"listViewEnabled"] boolValue];
    }
    if ([root[@"recentOpens"] isKindOfClass:[NSDictionary class]]) {
        NSMutableDictionary *opens = [NSMutableDictionary dictionary];
        for (NSString *key in root[@"recentOpens"]) {
            if ([key isKindOfClass:[NSString class]]) {
                opens[key] = [root[@"recentOpens"][key] isKindOfClass:[NSNumber class]] ? root[@"recentOpens"][key] : @(0);
            }
        }
        _recentOpens = opens;
    }
    [self migrateApplicationsWorkspace];
}

/// 目录型分类（典型就是「应用程序」）以磁盘为准：
/// ① 老数据里只有 items 快照的，补上 folder，新装 App 自动出现；
/// ② 已经有 folder 的，清掉遗留 items 快照，避免目录读不到时回落到过期列表。
- (void)migrateApplicationsWorkspace {
    BOOL changed = NO;
    for (NSMutableDictionary *workspace in self.workspaces) {
        NSString *folder = workspace[@"folder"];
        NSMutableArray *items = workspace[@"items"];
        if ([folder isKindOfClass:[NSString class]] && folder.length > 0) {
            if ([items isKindOfClass:[NSArray class]] && items.count > 0) {
                workspace[@"items"] = [NSMutableArray array];
                changed = YES;
            }
            continue;
        }
        if (![items isKindOfClass:[NSArray class]] || items.count < 3) { continue; }
        BOOL allInApplications = YES;
        for (NSDictionary *item in items) {
            NSString *path = item[@"path"];
            if (![path isKindOfClass:[NSString class]] || ![path hasPrefix:@"/Applications/"]) {
                allInApplications = NO;
                break;
            }
        }
        if (allInApplications) {
            workspace[@"folder"] = @"/Applications";
            workspace[@"items"] = [NSMutableArray array];
            changed = YES;
        }
    }
    if (changed) { [self save]; }
}

- (void)save {
    NSDictionary *root = @{
        @"workspaces": self.workspaces ?: @[],
        @"currentIndex": @(self.currentIndex),
        @"middleClickEnabled": @(self.middleClickEnabled),
        @"requiresOption": @(self.requiresOption),
        @"preferredWidth": @(self.preferredWidth),
        @"preferredHeight": @(self.preferredHeight),
        @"hotKeyCode": @(self.hotKeyCode),
        @"hotKeyModifiers": @(self.hotKeyModifiers),
        @"doubleTapOptionEnabled": @(self.doubleTapOptionEnabled),
        @"leftHandleEnabled": @(self.leftHandleEnabled),
        @"cornerHandleEnabled": @(self.cornerHandleEnabled),
        @"cornerActivationMode": @(self.cornerActivationMode),
        @"hotCornerEnabled": @(self.hotCornerEnabled),
        @"handleScale": @(self.handleScale),
        @"iconScale": @(self.iconScale),
        @"sortMode": @(self.sortMode),
        @"listViewEnabled": @(self.listViewEnabled),
        @"recentOpens": self.recentOpens ?: @{}
    };
    NSData *data = [NSJSONSerialization dataWithJSONObject:root options:NSJSONWritingPrettyPrinted error:NULL];
    [data writeToFile:[self storePath] atomically:YES];
}

- (NSMutableDictionary *)currentWorkspace {
    if (self.workspaces.count == 0) {
        self.workspaces = [[self class] defaultWorkspaces];
    }
    NSInteger index = MIN(MAX(0, self.currentIndex), (NSInteger)self.workspaces.count - 1);
    return self.workspaces[index];
}

- (NSArray<NSDictionary *> *)currentItems {
    NSArray *items = [self currentWorkspace][@"items"];
    return [items isKindOfClass:[NSArray class]] ? items : @[];
}

- (void)addURLs:(NSArray<NSURL *> *)urls {
    [self addURLs:urls toIndex:self.currentIndex];
}

- (void)addURLs:(NSArray<NSURL *> *)urls toIndex:(NSInteger)index {
    [self addURLs:urls toIndex:index silently:NO];
}

- (void)addURLs:(NSArray<NSURL *> *)urls toIndex:(NSInteger)index silently:(BOOL)silently {
    if (self.workspaces.count == 0) { self.workspaces = [[self class] defaultWorkspaces]; }
    NSInteger safeIndex = MIN(MAX(0, index), (NSInteger)self.workspaces.count - 1);
    NSMutableDictionary *workspace = self.workspaces[safeIndex];
    HubLog(@"add %lu urls to workspace %ld (current %ld)", (unsigned long)urls.count, (long)safeIndex, (long)self.currentIndex);
    NSMutableArray *items = workspace[@"items"];
    if (![items isKindOfClass:[NSMutableArray class]]) {
        items = [NSMutableArray array];
    }
    NSMutableSet *existing = [NSMutableSet set];
    for (NSDictionary *item in items) {
        if ([item[@"path"] isKindOfClass:[NSString class]]) {
            [existing addObject:item[@"path"]];
        }
    }
    for (NSURL *url in urls) {
        NSString *path = url.URLByStandardizingPath.path;
        if (path.length == 0 || [existing containsObject:path]) { continue; }
        [existing addObject:path];
        [items addObject:@{
            @"id": [[NSUUID UUID] UUIDString],
            @"path": path,
            @"addedAt": @([NSDate date].timeIntervalSince1970)
        }];
    }
    workspace[@"items"] = items;
    if (!silently) { [self save]; }
}

- (void)removeItemWithID:(NSString *)identifier {
    [self removeItemWithID:identifier fromIndex:self.currentIndex];
}

- (void)removeItemWithID:(NSString *)identifier fromIndex:(NSInteger)index {
    if (self.workspaces.count == 0) { return; }
    NSInteger safeIndex = MIN(MAX(0, index), (NSInteger)self.workspaces.count - 1);
    NSMutableDictionary *workspace = self.workspaces[safeIndex];
    NSMutableArray *items = workspace[@"items"];
    if (![items isKindOfClass:[NSMutableArray class]]) { return; }
    NSMutableArray *kept = [NSMutableArray array];
    for (NSDictionary *item in items) {
        if (![item[@"id"] isEqual:identifier]) { [kept addObject:item]; }
    }
    workspace[@"items"] = kept;
    [self save];
}

- (void)clearCurrent {
    [self currentWorkspace][@"items"] = [NSMutableArray array];
    [self save];
}

- (BOOL)isItemPinnedWithID:(NSString *)identifier {
    for (NSDictionary *item in self.currentItems) {
        if ([item[@"id"] isEqual:identifier]) { return [item[@"pinned"] boolValue]; }
    }
    return NO;
}

- (void)setItemPinned:(BOOL)pinned itemID:(NSString *)identifier {
    NSMutableArray *items = self.currentWorkspace[@"items"];
    if (![items isKindOfClass:[NSMutableArray class]]) { return; }
    for (NSMutableDictionary *item in items) {
        if ([item[@"id"] isEqual:identifier]) {
            if (pinned) { item[@"pinned"] = @YES; } else { [item removeObjectForKey:@"pinned"]; }
            break;
        }
    }
    [self save];
}

- (void)moveItemWithID:(NSString *)sourceID beforeItemID:(NSString *)targetID {
    NSMutableDictionary *ws = self.currentWorkspace;
    NSMutableArray *items = ws[@"items"];
    if (![items isKindOfClass:[NSMutableArray class]]) { return; }
    NSInteger source = -1, target = -1;
    for (NSInteger i = 0; i < (NSInteger)items.count; i++) {
        NSString *iid = items[i][@"id"];
        if ([iid isEqual:sourceID]) { source = i; }
        if ([iid isEqual:targetID]) { target = i; }
    }
    if (source < 0 || target < 0 || source == target) { return; }
    id obj = items[source];
    [items removeObjectAtIndex:source];
    // 移除源条目后，目标下标若在其后需回退一位
    if (target > source) { target -= 1; }
    NSInteger insertAt = MIN(MAX(0, target), (NSInteger)items.count);
    [items insertObject:obj atIndex:insertAt];
    ws[@"items"] = items;
    [self save];
}

- (NSMutableDictionary *)mutableItemWithID:(NSString *)identifier inArray:(NSMutableArray *)items {
    for (NSInteger i = 0; i < (NSInteger)items.count; i++) {
        NSMutableDictionary *item = items[i];
        if ([item[@"id"] isEqual:identifier]) {
            if (![item isKindOfClass:[NSMutableDictionary class]]) {
                item = [item mutableCopy];
                items[i] = item;
            }
            return item;
        }
    }
    return nil;
}

- (UInt32)hotKeyCodeForItemID:(NSString *)identifier {
    for (NSDictionary *item in self.currentItems) {
        if ([item[@"id"] isEqual:identifier]) { return [item[@"hotKeyCode"] unsignedIntValue]; }
    }
    return 0;
}

- (UInt32)hotKeyModifiersForItemID:(NSString *)identifier {
    for (NSDictionary *item in self.currentItems) {
        if ([item[@"id"] isEqual:identifier]) { return [item[@"hotKeyModifiers"] unsignedIntValue]; }
    }
    return 0;
}

- (void)setItemHotKeyCode:(UInt32)code modifiers:(UInt32)modifiers itemID:(NSString *)identifier {
    NSMutableArray *items = self.currentWorkspace[@"items"];
    if (![items isKindOfClass:[NSMutableArray class]]) { return; }
    NSMutableDictionary *item = [self mutableItemWithID:identifier inArray:items];
    if (!item) { return; }
    if (code == 0 || modifiers == 0) {
        [item removeObjectForKey:@"hotKeyCode"];
        [item removeObjectForKey:@"hotKeyModifiers"];
    } else {
        item[@"hotKeyCode"] = @(code);
        item[@"hotKeyModifiers"] = @(modifiers);
    }
    [self save];
}

- (void)clearItemHotKey:(NSString *)identifier {
    [self setItemHotKeyCode:0 modifiers:0 itemID:identifier];
}

- (NSArray<NSDictionary *> *)allHotKeyBoundItems {
    NSMutableArray *result = [NSMutableArray array];
    for (NSMutableDictionary *ws in self.workspaces) {
        NSMutableArray *items = ws[@"items"];
        if (![items isKindOfClass:[NSArray class]]) { continue; }
        for (NSDictionary *item in items) {
            UInt32 code = [item[@"hotKeyCode"] unsignedIntValue];
            UInt32 mods = [item[@"hotKeyModifiers"] unsignedIntValue];
            if (code != 0 && mods != 0) {
                [result addObject:@{ @"id": item[@"id"] ?: @"",
                                     @"code": @(code),
                                     @"modifiers": @(mods) }];
            }
        }
    }
    return result;
}

- (NSInteger)cleanMissingItems {
    NSMutableDictionary *ws = self.currentWorkspace;
    NSMutableArray *items = ws[@"items"];
    if (![items isKindOfClass:[NSMutableArray class]]) { return 0; }
    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableArray *kept = [NSMutableArray array];
    NSInteger removed = 0;
    for (NSDictionary *item in items) {
        NSString *path = item[@"path"];
        if ([path isKindOfClass:[NSString class]] && path.length > 0 && [fm fileExistsAtPath:path]) {
            [kept addObject:item];
        } else {
            removed++;
        }
    }
    if (removed > 0) { ws[@"items"] = kept; [self save]; }
    return removed;
}

- (NSArray<NSString *> *)duplicateItemIDsInCurrent {
    NSMutableArray<NSString *> *result = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    for (NSDictionary *item in self.currentItems) {
        NSString *path = item[@"path"];
        if (![path isKindOfClass:[NSString class]] || path.length == 0) { continue; }
        if ([seen containsObject:path]) {
            NSString *ident = item[@"id"];
            if ([ident isKindOfClass:[NSString class]]) { [result addObject:ident]; }
        } else {
            [seen addObject:path];
        }
    }
    return result;
}

- (NSInteger)removeDuplicateItemsInCurrent {
    NSArray<NSString *> *dups = [self duplicateItemIDsInCurrent];
    if (dups.count == 0) { return 0; }
    NSMutableSet<NSString *> *dupSet = [NSMutableSet setWithArray:dups];
    NSMutableArray *items = self.currentWorkspace[@"items"];
    if (![items isKindOfClass:[NSMutableArray class]]) { return 0; }
    NSMutableArray *kept = [NSMutableArray array];
    for (NSDictionary *item in items) {
        if (![dupSet containsObject:item[@"id"]]) { [kept addObject:item]; }
    }
    self.currentWorkspace[@"items"] = kept;
    [self save];
    return (NSInteger)dups.count;
}

- (BOOL)exportStoreToURL:(NSURL *)url error:(NSError **)error {
    NSData *data = [NSData dataWithContentsOfFile:[self storePath] options:0 error:error];
    if (!data) { return NO; }
    return [data writeToURL:url options:NSDataWritingAtomic error:error];
}

- (BOOL)importStoreFromURL:(NSURL *)url error:(NSError **)error {
    NSData *data = [NSData dataWithContentsOfURL:url options:0 error:error];
    if (!data) { return NO; }
    NSDictionary *root = [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingMutableContainers error:error];
    if (![root isKindOfClass:[NSDictionary class]]) {
        if (error) { *error = [NSError errorWithDomain:@"HolderGent" code:2 userInfo:@{NSLocalizedDescriptionKey:@"备份文件不是有效的配置"}]; }
        return NO;
    }
    NSArray *saved = root[@"workspaces"];
    if (![saved isKindOfClass:[NSArray class]] || saved.count == 0) {
        if (error) { *error = [NSError errorWithDomain:@"HolderGent" code:3 userInfo:@{NSLocalizedDescriptionKey:@"备份里没有分类数据"}]; }
        return NO;
    }
    if (![data writeToFile:[self storePath] atomically:YES]) {
        if (error) { *error = [NSError errorWithDomain:@"HolderGent" code:4 userInfo:@{NSLocalizedDescriptionKey:@"写入配置失败"}]; }
        return NO;
    }
    [self load];
    return YES;
}

- (void)markItemOpened:(NSString *)identifier {
    if (identifier.length == 0) { return; }
    NSTimeInterval now = [NSDate date].timeIntervalSince1970;
    NSMutableArray *items = self.currentWorkspace[@"items"];
    NSString *resolvedPath = identifier;  // 目录型条目 id 即路径，兜底直接用
    if ([items isKindOfClass:[NSMutableArray class]]) {
        for (NSMutableDictionary *item in items) {
            if ([item[@"id"] isEqual:identifier]) {
                item[@"lastOpened"] = @(now);
                NSString *path = item[@"path"];
                if ([path isKindOfClass:[NSString class]] && path.length > 0) { resolvedPath = path; }
                break;
            }
        }
    }
    self.recentOpens[resolvedPath] = @(now);
    [self save];
}

- (double)recentOpenedTimeForPath:(NSString *)path {
    if (![path isKindOfClass:[NSString class]] || path.length == 0) { return 0; }
    NSNumber *value = self.recentOpens[path];
    return [value doubleValue];
}

- (BOOL)isItemHiddenWithID:(NSString *)identifier {
    for (NSDictionary *item in self.currentItems) {
        if ([item[@"id"] isEqual:identifier]) { return [item[@"hidden"] boolValue]; }
    }
    return NO;
}

- (void)setItemHidden:(BOOL)hidden itemID:(NSString *)identifier {
    NSMutableArray *items = self.currentWorkspace[@"items"];
    if (![items isKindOfClass:[NSMutableArray class]]) { return; }
    for (NSMutableDictionary *item in items) {
        if ([item[@"id"] isEqual:identifier]) {
            if (hidden) { item[@"hidden"] = @YES; } else { [item removeObjectForKey:@"hidden"]; }
            break;
        }
    }
    [self save];
}

- (NSArray<NSDictionary *> *)hiddenItemsInCurrent {
    NSMutableArray *result = [NSMutableArray array];
    for (NSDictionary *item in self.currentItems) {
        if ([item[@"hidden"] boolValue]) { [result addObject:item]; }
    }
    return result;
}

- (void)unhideItemWithID:(NSString *)identifier {
    [self setItemHidden:NO itemID:identifier];
}

#pragma mark 工作空间增删改

- (NSInteger)addWorkspaceNamed:(NSString *)name {
    if (self.workspaces.count == 0) { self.workspaces = [NSMutableArray array]; }
    NSString *title = [name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (title.length == 0) { title = @"未命名"; }
    NSMutableDictionary *workspace = [@{
        @"id": [[NSUUID UUID] UUIDString],
        @"name": title,
        @"items": [NSMutableArray array]
    } mutableCopy];
    [self.workspaces addObject:workspace];
    self.currentIndex = (NSInteger)self.workspaces.count - 1;
    [self save];
    return self.currentIndex;
}

- (NSInteger)addWorkspaceWithFolder:(NSString *)folderPath {
    if (folderPath.length == 0) { return -1; }
    if (self.workspaces.count == 0) { self.workspaces = [NSMutableArray array]; }

    NSString *baseName = folderPath.lastPathComponent.length > 0 ? folderPath.lastPathComponent : folderPath;
    NSMutableSet<NSString *> *taken = [NSMutableSet set];
    for (NSDictionary *workspace in self.workspaces) {
        if ([workspace[@"name"] isKindOfClass:[NSString class]]) { [taken addObject:workspace[@"name"]]; }
    }
    NSString *name = baseName;
    NSInteger suffix = 2;
    while ([taken containsObject:name]) {
        name = [NSString stringWithFormat:@"%@ %ld", baseName, (long)suffix++];
    }

    NSMutableDictionary *workspace = [@{
        @"id": [[NSUUID UUID] UUIDString],
        @"name": name,
        @"items": [NSMutableArray array],
        @"folder": folderPath
    } mutableCopy];
    [self.workspaces addObject:workspace];
    self.currentIndex = (NSInteger)self.workspaces.count - 1;
    [self save];
    return self.currentIndex;
}

- (BOOL)removeWorkspaceAtIndex:(NSInteger)index {
    // 至少留一个：所有条目都挂在工作空间上，删空会让 + 之后无处可放
    if (self.workspaces.count <= 1) { return NO; }
    if (index < 0 || index >= (NSInteger)self.workspaces.count) { return NO; }
    [self.workspaces removeObjectAtIndex:index];
    if (self.currentIndex >= (NSInteger)self.workspaces.count) {
        self.currentIndex = (NSInteger)self.workspaces.count - 1;
    }
    [self save];
    return YES;
}

- (BOOL)renameWorkspaceAtIndex:(NSInteger)index toName:(NSString *)name {
    if (index < 0 || index >= (NSInteger)self.workspaces.count) { return NO; }
    NSString *title = [name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (title.length == 0) { return NO; }
    self.workspaces[index][@"name"] = title;
    [self save];
    return YES;
}

- (void)revealStoreFile {
    NSString *path = [self storePath];
    [[NSWorkspace sharedWorkspace] activateFileViewerSelectingURLs:@[[NSURL fileURLWithPath:path]]];
}

+ (NSMutableArray<NSMutableDictionary *> *)defaultWorkspaces {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *home = NSHomeDirectory();

    NSMutableArray *quickItems = [NSMutableArray array];
    NSArray *candidates = @[@"桌面", @"下载", @"文稿", @"Desktop", @"Downloads", @"Documents", @"开发台", @"项目"];
    NSMutableSet *seenPaths = [NSMutableSet set];
    for (NSString *name in candidates) {
        NSString *path = [home stringByAppendingPathComponent:name];
        BOOL isDir = NO;
        if (![fm fileExistsAtPath:path isDirectory:&isDir] || !isDir) { continue; }
        if ([seenPaths containsObject:path]) { continue; }
        [seenPaths addObject:path];
        [quickItems addObject:@{ @"id": [[NSUUID UUID] UUIDString], @"path": path }];
    }

    NSMutableArray *appItems = [NSMutableArray array];
    NSArray *contents = [fm contentsOfDirectoryAtPath:@"/Applications" error:NULL];
    NSMutableArray *bundles = [NSMutableArray array];
    for (NSString *name in contents) {
        if (![name.pathExtension.lowercaseString isEqualToString:@"app"]) { continue; }
        if ([name hasPrefix:@"."]) { continue; }
        [bundles addObject:[@"/Applications" stringByAppendingPathComponent:name]];
    }
    [bundles sortUsingSelector:@selector(localizedStandardCompare:)];
    NSUInteger limit = MIN(bundles.count, 80);
    for (NSUInteger i = 0; i < limit; i++) {
        [appItems addObject:@{ @"id": [[NSUUID UUID] UUIDString], @"path": bundles[i] }];
    }

    NSMutableArray *workspaces = [NSMutableArray array];
    [workspaces addObject:[@{ @"id": [[NSUUID UUID] UUIDString], @"name": @"常用", @"items": quickItems } mutableCopy]];
    [workspaces addObject:[@{ @"id": [[NSUUID UUID] UUIDString], @"name": @"应用程序", @"items": appItems } mutableCopy]];
    return workspaces;
}

@end

