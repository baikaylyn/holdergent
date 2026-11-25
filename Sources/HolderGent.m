#import <Cocoa/Cocoa.h>
#import <Carbon/Carbon.h>
#import <QuartzCore/QuartzCore.h>
#import <ApplicationServices/ApplicationServices.h>
#import <sys/file.h>
#import <fcntl.h>
#include <string.h>
#include <unistd.h>
#import <dispatch/dispatch.h>

static const CGFloat kPanelWidth = 1160.0;
static const CGFloat kMinPanelWidth = 620.0;
static const CGFloat kPanelHeight = 560.0;

/// 横版上限：宽度吃满屏幕（留 120pt 边距），但不无限拉宽，超过就让它折行
static CGFloat HubMaxPanelWidth(void) {
    NSScreen *screen = [NSScreen mainScreen];
    CGFloat visible = screen ? NSWidth(screen.visibleFrame) : 1440.0;
    return MIN(1280.0, MAX(720.0, visible - 120.0));
}
static const CGFloat kPanelRadius = 28.0;
static const CGFloat kItemWidth = 114.0;
static const CGFloat kItemHeight = 122.0;
static const CGFloat kGridPadding = 10.0;
static const CGFloat kGridSpacing = 8.0;
static const CGFloat kPathBarHeight = 22.0;
static const CGFloat kPathBarGap = 6.0;

#pragma mark - 配色（深色卡片风，对齐「流量监控器-联通版」）

/// 玻璃底色：中性深灰（叠在毛玻璃上，留一点透亮，不是纯黑板的死黑）
static NSColor *HubPageColor(void) {
    return [NSColor colorWithSRGBRed:0.098 green:0.102 blue:0.112 alpha:1.0];
}
/// 玻璃不透明度：太高会闷成实心、太低壁纸会脏
static CGFloat HubGlassTintAlpha(void) {
    return 0.62;
}
/// 玻璃上的一层白雾（按钮 / 选中胶囊底）
static NSColor *HubCardColor(void) {
    return [NSColor colorWithWhite:1.0 alpha:0.10];
}
/// 悬浮 / 选中时更亮一点的白雾
static NSColor *HubCardColorHover(void) {
    return [NSColor colorWithWhite:1.0 alpha:0.17];
}
/// 描边：玻璃边缘的亮线（浅色玻璃靠白线立起来，深色线会像脏边）
static NSColor *HubCardStroke(void) {
    return [NSColor colorWithWhite:1.0 alpha:0.20];
}
/// 主文字
static NSColor *HubTextPrimary(void) {
    return [NSColor colorWithWhite:1.0 alpha:0.96];
}
/// 次要文字
static NSColor *HubTextSecondary(void) {
    return [NSColor colorWithWhite:1.0 alpha:0.70];
}
/// 青色强调（进度条 / 选中）
static NSColor *HubAccentTeal(void) {
    return [NSColor colorWithSRGBRed:0.21 green:0.78 blue:0.73 alpha:1.0];
}
/// 暖色强调（告警 / 拖放目标）
static NSColor *HubAccentWarm(void) {
    return [NSColor colorWithSRGBRed:0.94 green:0.38 blue:0.23 alpha:1.0];
}

/// 圆角遮罩：让毛玻璃本体按圆角裁切（比 layer.cornerRadius 更干净，不会在四角发灰）
static NSImage *HubRoundedMask(CGFloat radius) {
    CGFloat edge = radius * 2.0 + 2.0;
    NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(edge, edge)];
    [image lockFocus];
    [[NSColor blackColor] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(0, 0, edge, edge) xRadius:radius yRadius:radius] fill];
    [image unlockFocus];
    image.capInsets = NSEdgeInsetsMake(radius, radius, radius, radius);
    image.resizingMode = NSImageResizingModeStretch;
    return image;
}

static NSString *const kHubDebugLog = @"/tmp/holdergent.log";

static void HubLog(NSString *format, ...) {
    if (![[NSFileManager defaultManager] fileExistsAtPath:@"/tmp/holdergent-debug"]) { return; }
    va_list args;
    va_start(args, format);
    NSString *message = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    NSString *line = [NSString stringWithFormat:@"%@ %@\n", [NSDate date], message];
    NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath:kHubDebugLog];
    if (!handle) {
        [line writeToFile:kHubDebugLog atomically:YES encoding:NSUTF8StringEncoding error:NULL];
        return;
    }
    [handle seekToEndOfFile];
    [handle writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
    [handle closeFile];
}

#pragma mark - Store

@interface Store : NSObject
@property (nonatomic, strong) NSMutableArray<NSMutableDictionary *> *workspaces;
@property (nonatomic, assign) NSInteger currentIndex;
@property (nonatomic, assign) BOOL middleClickEnabled;
@property (nonatomic, assign) BOOL requiresOption;
/// 用户手动拖拽后的窗口尺寸；0 表示按内容自适应
@property (nonatomic, assign) CGFloat preferredWidth;
@property (nonatomic, assign) CGFloat preferredHeight;
/// 呼出快捷键（Carbon keyCode + 修饰符）
@property (nonatomic, assign) UInt32 hotKeyCode;
@property (nonatomic, assign) UInt32 hotKeyModifiers;
/// 双击 ⌥ 呼出（无需组合键）
@property (nonatomic, assign) BOOL doubleTapOptionEnabled;
/// 左侧把手（拖出抽屉）
@property (nonatomic, assign) BOOL leftHandleEnabled;
/// 左下角呼出方式：0=点击 L 形角标（默认），1=鼠标滑到左下角（触发角）
/// 两者在同一物理位置，互斥单选；拖动角标拉抽屉与 ⌥ 缩放不受此值影响
@property (nonatomic, assign) NSInteger cornerActivationMode;
/// 左下角触发开关（保留字段兼容老 store；实际生效与否看 cornerActivationMode）
@property (nonatomic, assign) BOOL hotCornerEnabled;
/// 左下角 L 形角标的缩放（0.7…1.8），⌥ 拖动角标或菜单档位调整
@property (nonatomic, assign) CGFloat handleScale;
/// 网格图标缩放：0.65（小）…1.0（默认）…1.6（大），滑轨调节
@property (nonatomic, assign) CGFloat iconScale;
/// 测试专用：把 store.json 指到别处（nil = 默认 Application Support）
@property (nonatomic, copy) NSString *storePathOverride;
+ (instancetype)shared;
- (NSMutableDictionary *)currentWorkspace;
- (NSArray<NSDictionary *> *)currentItems;
- (void)addURLs:(NSArray<NSURL *> *)urls;
- (void)addURLs:(NSArray<NSURL *> *)urls toIndex:(NSInteger)index;
- (void)addURLs:(NSArray<NSURL *> *)urls toIndex:(NSInteger)index silently:(BOOL)silently;
- (void)removeItemWithID:(NSString *)identifier;
- (void)removeItemWithID:(NSString *)identifier fromIndex:(NSInteger)index;
- (void)clearCurrent;
- (void)save;
- (void)revealStoreFile;
/// 新建工作空间（追加到末尾并切过去），返回新下标
- (NSInteger)addWorkspaceNamed:(NSString *)name;
/// 用一个现有文件夹当分类：标签名取文件夹名，网格直接展示该文件夹内容
- (NSInteger)addWorkspaceWithFolder:(NSString *)folderPath;
- (BOOL)removeWorkspaceAtIndex:(NSInteger)index;
- (BOOL)renameWorkspaceAtIndex:(NSInteger)index toName:(NSString *)name;
/// 测试专用：用指定路径新建实例（nil = 默认路径）
- (instancetype)initWithStorePath:(NSString *)path;
@end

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
        _cornerActivationMode = 0;
        _hotCornerEnabled = YES;
        _handleScale = 1.0;
        _iconScale = 1.0;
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
        @"cornerActivationMode": @(self.cornerActivationMode),
        @"hotCornerEnabled": @(self.hotCornerEnabled),
        @"handleScale": @(self.handleScale),
        @"iconScale": @(self.iconScale)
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
        [items addObject:@{ @"id": [[NSUUID UUID] UUIDString], @"path": path }];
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

#pragma mark - 度量与路径

/// 图标缩放（滑轨 0.65…1.6）。所有网格尺寸都从这里取，改滑轨即刻重排。
static CGFloat HubIconScale(void) {
    CGFloat scale = Store.shared.iconScale;
    if (!(scale > 0.1)) { scale = 1.0; }
    return MAX(0.65, MIN(1.6, scale));
}

static CGFloat HubItemWidth(void)  { return round(kItemWidth * HubIconScale()); }
static CGFloat HubItemHeight(void) { return round(kItemHeight * HubIconScale()); }
static CGFloat HubIconSide(void)   { return round(62.0 * HubIconScale()); }

/// 能不能「进到里面看」：.app / .bundle 的 isDirectory 也是 YES，但双击应当是打开而不是浏览
static BOOL HubPathIsBrowsableDirectory(NSString *path) {
    if (path.length == 0) { return NO; }
    NSURL *url = [NSURL fileURLWithPath:path];
    NSNumber *isDir = nil;
    NSNumber *isPackage = nil;
    [url getResourceValue:&isDir forKey:NSURLIsDirectoryKey error:NULL];
    [url getResourceValue:&isPackage forKey:NSURLIsPackageKey error:NULL];
    return isDir.boolValue && !isPackage.boolValue;
}

/// 目标已存在时退让为「名字 2」「名字 3」…，避免拖入同名文件直接覆盖
static NSString *HubAvailableDestination(NSString *directory, NSString *filename) {
    NSFileManager *fileManager = [NSFileManager defaultManager];
    NSString *candidate = [directory stringByAppendingPathComponent:filename];
    if (![fileManager fileExistsAtPath:candidate]) { return candidate; }
    NSString *base = filename.stringByDeletingPathExtension;
    NSString *ext = filename.pathExtension;
    for (NSInteger i = 2; i < 999; i++) {
        NSString *name = ext.length > 0
            ? [NSString stringWithFormat:@"%@ %ld.%@", base, (long)i, ext]
            : [NSString stringWithFormat:@"%@ %ld", base, (long)i];
        candidate = [directory stringByAppendingPathComponent:name];
        if (![fileManager fileExistsAtPath:candidate]) { return candidate; }
    }
    return [directory stringByAppendingPathComponent:[NSUUID UUID].UUIDString];
}

/// 路径条显示：~/ 缩写
static NSString *HubDisplayPath(NSString *path) {
    if (path.length == 0) { return @""; }
    NSString *home = NSHomeDirectory();
    if ([path isEqualToString:home]) { return @"~"; }
    if ([path hasPrefix:[home stringByAppendingString:@"/"]]) {
        return [@"~" stringByAppendingString:[path substringFromIndex:home.length]];
    }
    return path;
}

#pragma mark - Panel actions

@protocol HubPanelActions <NSObject>
- (void)hidePanel;
- (void)refreshContent;
/// 双击：文件夹进面板内浏览，其它交给系统默认程序
- (void)openItem:(NSDictionary *)item;
/// 拖拽悬停在文件夹上（spring-load）
- (void)springLoadPath:(NSString *)path;
- (void)cancelSpringLoad;
@end

#pragma mark - Drop container

@interface DropEffectView : NSVisualEffectView
@property (nonatomic, copy) void (^onFiles)(NSArray<NSURL *> *urls);
@property (nonatomic, copy) void (^onDragEnter)(NSArray<NSURL *> *urls);
@property (nonatomic, copy) void (^onDragMove)(NSPoint point);
@property (nonatomic, copy) void (^onDragExit)(void);
@property (nonatomic, copy) void (^onLiveResize)(void);
@property (nonatomic, copy) void (^onResizeFinished)(NSSize finalSize);
@end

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
    CGFloat corner = 24.0;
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

#pragma mark - Item view

@interface HubItemView : NSView <NSDraggingSource>
@property (nonatomic, strong) NSDictionary *item;
@property (nonatomic, weak) id<HubPanelActions> controller;
@property (nonatomic, strong) NSImageView *iconView;
@property (nonatomic, strong) NSTextField *label;
@property (nonatomic, assign, readonly, getter=isHovered) BOOL hovered;
@property (nonatomic, assign, readonly, getter=isDropTarget) BOOL dropTarget;
- (void)setHovered:(BOOL)hovered animated:(BOOL)animated;
- (void)setDropTarget:(BOOL)target;
/// 这个格子是不是「能进去看」的文件夹
- (BOOL)isBrowsable;
/// 跟着 HubIconScale() 重新算字号与内部布局（滑动滑轨时逐格调用）
- (void)applyIconScale;
@end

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

#pragma mark - Grid

@interface HubGridView : NSView
@property (nonatomic, copy) NSArray<NSDictionary *> *items;
@property (nonatomic, weak) id<HubPanelActions> controller;
- (void)reflowWithWidth:(CGFloat)width;
- (void)clearHover;
- (HubItemView *)itemViewAtPoint:(NSPoint)point;
- (HubItemView *)highlightDropTargetAtPoint:(NSPoint)point;
@end

@implementation HubGridView {
    NSTrackingArea *_hoverTracking;
}

- (BOOL)isFlipped { return YES; }

- (void)setItems:(NSArray<NSDictionary *> *)items {
    _items = [items copy];
    for (NSView *view in self.subviews) { [view removeFromSuperview]; }
    for (NSDictionary *item in _items) {
        HubItemView *view = [[HubItemView alloc] initWithItem:item controller:self.controller];
        [self addSubview:view];
    }
    [self clearHover];
    if (self.enclosingScrollView) {
        [self reflowWithWidth:self.enclosingScrollView.contentSize.width];
    }
}

/// 悬浮态由网格统一判定：任何时刻只有鼠标下那一格高亮，避免视图重建后残留
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (_hoverTracking) { [self removeTrackingArea:_hoverTracking]; }
    _hoverTracking = [[NSTrackingArea alloc] initWithRect:self.bounds
                                                  options:(NSTrackingMouseMoved | NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways | NSTrackingInVisibleRect)
                                                    owner:self
                                                 userInfo:nil];
    [self addTrackingArea:_hoverTracking];
}

- (void)mouseEntered:(NSEvent *)event {
    [self updateHoverAtPoint:[self convertPoint:event.locationInWindow fromView:nil]];
}

- (void)mouseMoved:(NSEvent *)event {
    [self updateHoverAtPoint:[self convertPoint:event.locationInWindow fromView:nil]];
}

- (void)mouseExited:(NSEvent *)event {
    [self clearHover];
}

- (void)updateHoverAtPoint:(NSPoint)point {
    for (NSView *view in self.subviews) {
        if (![view isKindOfClass:[HubItemView class]]) { continue; }
        HubItemView *itemView = (HubItemView *)view;
        [itemView setHovered:NSPointInRect(point, itemView.frame) animated:YES];
    }
}

- (void)clearHover {
    for (NSView *view in self.subviews) {
        if (![view isKindOfClass:[HubItemView class]]) { continue; }
        HubItemView *itemView = (HubItemView *)view;
        [itemView setHovered:NO animated:NO];
        [itemView setDropTarget:NO];
    }
}

- (HubItemView *)itemViewAtPoint:(NSPoint)point {
    for (NSView *view in self.subviews) {
        if (![view isKindOfClass:[HubItemView class]]) { continue; }
        if (NSPointInRect(point, view.frame)) { return (HubItemView *)view; }
    }
    return nil;
}

/// 拖拽经过时高亮「会被放进去」的那一格
- (HubItemView *)highlightDropTargetAtPoint:(NSPoint)point {
    HubItemView *found = nil;
    for (NSView *view in self.subviews) {
        if (![view isKindOfClass:[HubItemView class]]) { continue; }
        HubItemView *itemView = (HubItemView *)view;
        BOOL hit = NSPointInRect(point, itemView.frame);
        if (hit && itemView.isBrowsable) {
            found = itemView;
            [itemView setDropTarget:YES];
        } else {
            [itemView setDropTarget:NO];
        }
    }
    return found;
}

- (void)reflowWithWidth:(CGFloat)width {
    if (width <= 0) { return; }
    CGFloat itemWidth = HubItemWidth();
    CGFloat itemHeight = HubItemHeight();
    CGFloat usable = width - kGridPadding * 2.0;
    NSInteger columns = MAX(1, (NSInteger)floor((usable + kGridSpacing + 3.0) / (itemWidth + kGridSpacing)));

    NSArray<NSView *> *views = self.subviews;
    for (NSInteger index = 0; index < (NSInteger)views.count; index++) {
        NSInteger column = index % columns;
        NSInteger row = index / columns;
        views[index].frame = NSMakeRect(kGridPadding + column * (itemWidth + kGridSpacing),
                                        kGridPadding + row * (itemHeight + kGridSpacing),
                                        itemWidth,
                                        itemHeight);
        if ([views[index] isKindOfClass:[HubItemView class]]) {
            [(HubItemView *)views[index] applyIconScale];
        }
    }

    NSInteger rows = MAX(1, (NSInteger)ceil((double)views.count / (double)columns));
    CGFloat height = kGridPadding * 2.0 + rows * itemHeight + (rows - 1) * kGridSpacing;
    self.frame = NSMakeRect(0, 0, width, height);
}

@end

#pragma mark - Panel

@interface WheelPanel : NSPanel
@end

@implementation WheelPanel
- (BOOL)canBecomeKey { return YES; }
- (BOOL)canBecomeMain { return NO; }
@end

#pragma mark - Tab pill

@interface HubTabButton : NSButton
@property (nonatomic, assign, getter=isSelectedTab) BOOL selectedTab;
@end

@implementation HubTabButton {
    NSTrackingArea *_area;
    BOOL _hovered;
}

- (instancetype)initWithTitle:(NSString *)title tag:(NSInteger)tag target:(id)target action:(SEL)action {
    self = [super initWithFrame:NSZeroRect];
    if (!self) { return nil; }
    self.title = title;
    self.bordered = NO;
    self.bezelStyle = NSBezelStyleInline;
    self.font = [NSFont systemFontOfSize:12.5 weight:NSFontWeightMedium];
    self.alignment = NSTextAlignmentCenter;
    self.tag = tag;
    self.target = target;
    self.action = action;
    self.wantsLayer = YES;
    self.layer.cornerRadius = 15.0;
    if ([self.layer respondsToSelector:@selector(setCornerCurve:)]) {
        self.layer.cornerCurve = kCACornerCurveContinuous;
    }
    [self updateAppearanceAnimated:NO];
    return self;
}

- (void)setSelectedTab:(BOOL)selectedTab {
    if (_selectedTab == selectedTab) { return; }
    _selectedTab = selectedTab;
    [self updateAppearanceAnimated:YES];
}

- (NSSize)intrinsicContentSize {
    NSSize base = [super intrinsicContentSize];
    return NSMakeSize(base.width + 28.0, 30.0);
}

- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (_area) { [self removeTrackingArea:_area]; }
    _area = [[NSTrackingArea alloc] initWithRect:self.bounds
                                         options:(NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways | NSTrackingInVisibleRect)
                                           owner:self
                                        userInfo:nil];
    [self addTrackingArea:_area];
}

- (void)mouseEntered:(NSEvent *)event {
    _hovered = YES;
    [self updateAppearanceAnimated:YES];
}

- (void)mouseExited:(NSEvent *)event {
    _hovered = NO;
    [self updateAppearanceAnimated:YES];
}

/// 右键弹控制器给的菜单（重命名 / 添加文件 / 删除）
- (void)rightMouseDown:(NSEvent *)event {
    if (!self.menu) { return; }
    [NSMenu popUpContextMenu:self.menu withEvent:event forView:self];
}

- (void)updateAppearanceAnimated:(BOOL)animated {
    NSColor *textColor = self.selectedTab
        ? HubTextPrimary()
        : (_hovered ? [NSColor colorWithWhite:1.0 alpha:0.92] : HubTextSecondary());
    self.attributedTitle = [[NSAttributedString alloc] initWithString:(self.title ?: @"")
                                                           attributes:@{
        NSForegroundColorAttributeName: textColor,
        NSFontAttributeName: [NSFont systemFontOfSize:12.5 weight:NSFontWeightMedium]
    }];

    NSColor *background = self.selectedTab
        ? HubCardColorHover()
        : ([NSColor colorWithWhite:1.0 alpha:(_hovered ? 0.06 : 0.0)]);

    [CATransaction begin];
    [CATransaction setAnimationDuration:animated ? 0.2 : 0.0];
    [CATransaction setAnimationTimingFunction:[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut]];
    self.layer.backgroundColor = background.CGColor;
    self.layer.borderWidth = self.selectedTab ? 1.0 : 0.0;
    self.layer.borderColor = (self.selectedTab ? HubCardStroke() : [NSColor clearColor]).CGColor;
    [CATransaction commit];
}

@end

@interface HubPanelController : NSObject <HubPanelActions>
@property (nonatomic, assign, readonly) BOOL isVisible;
@property (nonatomic, copy) void (^onAddRequest)(void);
@property (nonatomic, copy) void (^onWorkspaceChange)(NSInteger index);
/// 面板出现/收起：AppDelegate 用它把左下角 L 形角标一起藏/显，避免压在面板边上
@property (nonatomic, copy) void (^onPresentationChange)(BOOL shown);
- (NSWindow *)panelWindow;
- (void)show;
- (void)hide;
- (void)hideIfVisible;
- (void)refresh;
/// 浏览态：nil 表示在工作空间顶层
- (BOOL)isBrowsing;
- (NSString *)browsePath;
- (void)exitBrowseToWorkspace;
- (void)goUpOneLevel;
/// 菜单栏入口复用面板里的同名动作
- (void)newWorkspaceTapped:(id)sender;
- (void)newFolderWorkspaceAction:(id)sender;
/// 手动刷新（重读当前目录，例如刚装完 App 想立刻看到）
- (void)forceRefreshContent;
/// 用户手动拖过边缘：记住尺寸，并让抽屉锚点跟着新的左/下边
- (void)commitManualFrame;
/// 递归清掉自定义子层上残留的隐式动画（改尺寸收尾时兜底）
- (void)stripLayerAnimations:(CALayer *)layer;
/// 左下角触发：面板在这块屏的左下角「浮现」（缩放+淡入），而不是从左边滑出
- (void)showFromBottomLeftCorner:(NSScreen *)screen;
/// 抽屉从哪块屏的把手拉出来就钉在哪块屏（收起后自动解锁）
- (void)pinToScreen:(NSScreen *)screen;
/// 屏幕排列变了：抽屉就地归位，别留在已经不存在的坐标上
- (void)resetLeftAnchorForScreenChange;
@end

@implementation HubPanelController {
    WheelPanel *_panel;
    DropEffectView *_background;
    NSScrollView *_scroll;
    HubGridView *_grid;
    NSStackView *_tabStack;
    NSButton *_addButton;
    NSTextField *_emptyLabel;
    NSView *_divider;
    NSStackView *_header;
    CALayer *_tintLayer;
    CAShapeLayer *_borderLayer;
    BOOL _hasBeenPositioned;
    NSTimer *_leftTimer;
    BOOL _leftDockMode;
    CGFloat _leftProgress;
    CGFloat _leftTargetX;
    CGFloat _leftBaseY;
    // 抽屉所属屏幕：从哪块屏的把手拉出就贴哪块屏，收起后置空
    __weak NSScreen *_pinnedScreen;
    // 左下角浮现态：改尺寸时钉住左下角，不要按中心缩放
    BOOL _anchoredToCorner;
    CALayer *_glassLayer;
    CAGradientLayer *_topSheen;
    CAGradientLayer *_bottomShade;
    CAGradientLayer *_sweepLayer;
    CAShapeLayer *_rimLayer;
    CAGradientLayer *_rimMask;
    NSTimer *_frameTimer;

    // 面板内浏览
    NSString *_browsePath;
    NSStackView *_pathBar;
    NSButton *_backButton;
    NSTextField *_pathLabel;
    NSButton *_bookmarkButton;

    // 图标大小滑轨
    NSSlider *_sizeSlider;
    NSImageView *_sizeGlyph;
    NSTimer *_sizeCommitTimer;

    // 跟随目录的分类：目录一有增删就自动重排（装 App 后不用重开面板）
    dispatch_source_t _dirWatcher;
    NSString *_watchedDir;
    NSTimer *_watchCoalesceTimer;

    // 用户手动改过窗口几何（尺寸 + 左/下边），之后不再强行居中
    BOOL _manualGeometry;

    // 拖入提示与 spring-load
    NSView *_dropBadge;
    NSTextField *_dropLabel;
    NSTimer *_springTimer;
    NSString *_springPath;
    BOOL _dragging;
}

- (instancetype)init {
    self = [super init];
    if (!self) { return nil; }

    _panel = [[WheelPanel alloc] initWithContentRect:NSMakeRect(0, 0, kPanelWidth, kPanelHeight)
                                           styleMask:(NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel)
                                             backing:NSBackingStoreBuffered
                                               defer:NO];
    _panel.opaque = NO;
    _panel.backgroundColor = NSColor.clearColor;
    _panel.hasShadow = YES;
    _panel.level = NSFloatingWindowLevel;
    _panel.floatingPanel = YES;
    _panel.becomesKeyOnlyIfNeeded = NO;
    _panel.hidesOnDeactivate = NO;
    _panel.movableByWindowBackground = NO;
    _panel.acceptsMouseMovedEvents = YES;
    _panel.animationBehavior = NSWindowAnimationBehaviorNone;
    _panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary | NSWindowCollectionBehaviorIgnoresCycle;

    _background = [[DropEffectView alloc] initWithFrame:NSMakeRect(0, 0, kPanelWidth, kPanelHeight)];
    // 浅色毛玻璃：材质用 popover（NSPopover 就是这套），外观锁 VibrantLight，
    // 否则跟着系统深色模式走，暖灰会被拉回冷黑。
    _background.material = NSVisualEffectMaterialHUDWindow;
    _background.blendingMode = NSVisualEffectBlendingModeBehindWindow;
    _background.state = NSVisualEffectStateActive;
    _background.appearance = [NSAppearance appearanceNamed:NSAppearanceNameVibrantDark];
    _background.maskImage = HubRoundedMask(kPanelRadius);
    _background.wantsLayer = YES;

    _tintLayer = [CALayer layer];
    // 暖灰半透底：让壁纸的色块隐约透上来，但不至于把白色文字吃掉
    _tintLayer.backgroundColor = [HubPageColor() colorWithAlphaComponent:HubGlassTintAlpha()].CGColor;
    [_background.layer addSublayer:_tintLayer];

    // 液态玻璃：顶部高光 / 底部压暗 / 扫光 / 渐隐描边
    _glassLayer = [CALayer layer];
    _glassLayer.cornerRadius = kPanelRadius;
    if ([_glassLayer respondsToSelector:@selector(setCornerCurve:)]) {
        _glassLayer.cornerCurve = kCACornerCurveContinuous;
    }
    _glassLayer.masksToBounds = YES;
    [_background.layer addSublayer:_glassLayer];

    _topSheen = [CAGradientLayer layer];
    // 浅色玻璃的顶部反光要更实，否则整块像塑料片
    _topSheen.colors = @[(id)[NSColor colorWithWhite:1.0 alpha:0.105].CGColor,
                         (id)[NSColor colorWithWhite:1.0 alpha:0.035].CGColor,
                         (id)[NSColor colorWithWhite:1.0 alpha:0.0].CGColor];
    _topSheen.locations = @[@0.0, @0.28, @0.60];
    _topSheen.startPoint = CGPointMake(0.5, 1.0);
    _topSheen.endPoint = CGPointMake(0.5, 0.0);
    [_glassLayer addSublayer:_topSheen];

    _bottomShade = [CAGradientLayer layer];
    _bottomShade.colors = @[(id)[NSColor colorWithWhite:0.0 alpha:0.0].CGColor,
                            (id)[NSColor colorWithWhite:0.0 alpha:0.24].CGColor];
    _bottomShade.locations = @[@0.55, @1.0];
    _bottomShade.startPoint = CGPointMake(0.5, 1.0);
    _bottomShade.endPoint = CGPointMake(0.5, 0.0);
    [_glassLayer addSublayer:_bottomShade];

    _sweepLayer = [CAGradientLayer layer];
    _sweepLayer.colors = @[(id)[NSColor colorWithWhite:1.0 alpha:0.0].CGColor,
                           (id)[NSColor colorWithWhite:1.0 alpha:0.09].CGColor,
                           (id)[NSColor colorWithWhite:1.0 alpha:0.0].CGColor];
    _sweepLayer.locations = @[@0.0, @0.5, @1.0];
    _sweepLayer.startPoint = CGPointMake(0.0, 1.0);
    _sweepLayer.endPoint = CGPointMake(1.0, 0.0);
    _sweepLayer.opacity = 0.0;
    [_glassLayer addSublayer:_sweepLayer];

    // 外框描边：用户不要「白圈」，这里直接不画。
    // 层还留着（布局里会摆 frame），描边色为 nil 等于隐形，以后想加回来只改这一处。
    _rimLayer = [CAShapeLayer layer];
    _rimLayer.fillColor = nil;
    _rimLayer.strokeColor = nil;
    _rimLayer.lineWidth = 0.0;
    [_background.layer addSublayer:_rimLayer];

    _rimMask = [CAGradientLayer layer];
    _rimMask.colors = @[(id)[NSColor whiteColor].CGColor,
                        (id)[NSColor colorWithWhite:1.0 alpha:0.22].CGColor];
    _rimMask.startPoint = CGPointMake(0.5, 1.0);
    _rimMask.endPoint = CGPointMake(0.5, 0.0);
    _rimLayer.mask = _rimMask;
    __weak typeof(self) weakSelf = self;
    _background.onFiles = ^(NSArray<NSURL *> *urls) {
        [weakSelf handleDroppedURLs:urls];
    };
    _background.onDragEnter = ^(NSArray<NSURL *> *urls) {
        [weakSelf dragEnteredWithURLs:urls];
    };
    _background.onDragMove = ^(NSPoint point) {
        [weakSelf dragMovedToPoint:point];
    };
    _background.onDragExit = ^{
        [weakSelf dragEndedFeedback];
    };
    _background.onLiveResize = ^{
        [weakSelf layoutForCurrentSize];
    };
    _background.onResizeFinished = ^(NSSize finalSize) {
        HubPanelController *strongSelf = weakSelf;
        if (!strongSelf) { return; }
        [strongSelf commitManualFrame];
        [strongSelf stripLayerAnimations:strongSelf->_background.layer];
        [strongSelf layoutForCurrentSize];
        [strongSelf->_panel display];
    };
    _panel.contentView = _background;

    _tabStack = [[NSStackView alloc] initWithFrame:NSZeroRect];
    _tabStack.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    _tabStack.spacing = 2.0;
    _tabStack.alignment = NSLayoutAttributeCenterY;
    _tabStack.distribution = NSStackViewDistributionFill;
    [_tabStack setContentHuggingPriority:NSLayoutPriorityRequired - 1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    [_tabStack setContentCompressionResistancePriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];

    NSImage *plus = [NSImage imageWithSystemSymbolName:@"plus" accessibilityDescription:@"新建工作空间"];
    plus = [plus imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:12.0 weight:NSFontWeightSemibold]];
    _addButton = [NSButton buttonWithImage:plus target:self action:@selector(addMenuTapped:)];
    _addButton.bordered = NO;
    _addButton.imagePosition = NSImageOnly;
    _addButton.translatesAutoresizingMaskIntoConstraints = NO;
    [_addButton.widthAnchor constraintEqualToConstant:26.0].active = YES;
    [_addButton.heightAnchor constraintEqualToConstant:26.0].active = YES;
    _addButton.toolTip = @"新建分类：可以直接拿现有文件夹当分类";
    _addButton.wantsLayer = YES;
    _addButton.layer.cornerRadius = 13.0;
    if ([_addButton.layer respondsToSelector:@selector(setCornerCurve:)]) {
        _addButton.layer.cornerCurve = kCACornerCurveContinuous;
    }
    _addButton.layer.backgroundColor = HubCardColor().CGColor;
    _addButton.layer.borderWidth = 1.0;
    _addButton.layer.borderColor = HubCardStroke().CGColor;
    // 玻璃上是浅外观，模板图标默认会被染成深色，这里强制白色
    if ([_addButton respondsToSelector:@selector(setContentTintColor:)]) {
        _addButton.contentTintColor = HubTextPrimary();
    }

    // 图标大小滑轨：左侧小方格提示「这是缩放」，右侧无数字，避免和窗口宽度抢空间
    NSImage *gridGlyph = [NSImage imageWithSystemSymbolName:@"square.grid.3x3.fill" accessibilityDescription:@"图标大小"];
    gridGlyph = [gridGlyph imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:11.0 weight:NSFontWeightMedium]];
    _sizeGlyph = [[NSImageView alloc] initWithFrame:NSZeroRect];
    _sizeGlyph.image = gridGlyph;
    _sizeGlyph.contentTintColor = HubTextSecondary();
    _sizeGlyph.translatesAutoresizingMaskIntoConstraints = NO;
    [_sizeGlyph.widthAnchor constraintEqualToConstant:14.0].active = YES;
    [_sizeGlyph.heightAnchor constraintEqualToConstant:14.0].active = YES;
    _sizeGlyph.toolTip = @"图标大小";

    _sizeSlider = [NSSlider sliderWithValue:HubIconScale() minValue:0.65 maxValue:1.6 target:self action:@selector(sizeSliderChanged:)];
    _sizeSlider.controlSize = NSControlSizeSmall;
    _sizeSlider.translatesAutoresizingMaskIntoConstraints = NO;
    [_sizeSlider.widthAnchor constraintEqualToConstant:78.0].active = YES;
    _sizeSlider.toolTip = @"拖动调整图标大小（0.65×–1.6×）";
    _sizeSlider.continuous = YES;
    if ([_sizeSlider respondsToSelector:@selector(setTrackFillColor:)]) {
        _sizeSlider.trackFillColor = HubAccentTeal();
    }

    NSView *spacer = [[NSView alloc] initWithFrame:NSZeroRect];
    [spacer setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];

    _header = [NSStackView stackViewWithViews:@[_tabStack, _addButton, spacer, _sizeGlyph, _sizeSlider]];
    _header.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    _header.spacing = 10.0;
    _header.alignment = NSLayoutAttributeCenterY;
    _header.distribution = NSStackViewDistributionFill;
    _header.edgeInsets = NSEdgeInsetsMake(0, 0, 0, 2);
    // 头部靠手写 frame 定位：必须关掉「由约束决定尺寸」，否则整条会塌成内容宽度、滑轨挤到中间
    _header.translatesAutoresizingMaskIntoConstraints = YES;
    _header.autoresizingMask = NSViewNotSizable;
    [_background addSubview:_header];

    // 浏览态路径条：返回 / 路径 / 收藏，只在进入文件夹后出现
    _backButton = [NSButton buttonWithImage:[self chevronImage] target:self action:@selector(backTapped:)];
    _backButton.bordered = NO;
    _backButton.imagePosition = NSImageOnly;
    _backButton.translatesAutoresizingMaskIntoConstraints = NO;
    [_backButton.widthAnchor constraintEqualToConstant:22.0].active = YES;
    [_backButton.heightAnchor constraintEqualToConstant:22.0].active = YES;
    _backButton.toolTip = @"返回上一级（⌫）";

    _pathLabel = [NSTextField labelWithString:@""];
    _pathLabel.font = [NSFont systemFontOfSize:11.5 weight:NSFontWeightMedium];
    _pathLabel.textColor = HubTextSecondary();
    _pathLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
    [_pathLabel setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    [_pathLabel setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];

    _bookmarkButton = [NSButton buttonWithImage:[self starImage] target:self action:@selector(bookmarkTapped:)];
    _bookmarkButton.bordered = NO;
    _bookmarkButton.imagePosition = NSImageOnly;
    _bookmarkButton.translatesAutoresizingMaskIntoConstraints = NO;
    [_bookmarkButton.widthAnchor constraintEqualToConstant:22.0].active = YES;
    [_bookmarkButton.heightAnchor constraintEqualToConstant:22.0].active = YES;
    _bookmarkButton.toolTip = @"把当前文件夹加入工作空间";

    _pathBar = [NSStackView stackViewWithViews:@[_backButton, _pathLabel, _bookmarkButton]];
    _pathBar.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    _pathBar.spacing = 8.0;
    _pathBar.alignment = NSLayoutAttributeCenterY;
    _pathBar.distribution = NSStackViewDistributionFill;
    _pathBar.hidden = YES;
    [_background addSubview:_pathBar];

    _divider = [[NSView alloc] initWithFrame:NSZeroRect];
    _divider.wantsLayer = YES;
    _divider.layer.backgroundColor = [NSColor colorWithWhite:1.0 alpha:0.07].CGColor;
    [_background addSubview:_divider];

    _scroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    _scroll.drawsBackground = NO;
    _scroll.hasVerticalScroller = YES;
    _scroll.hasHorizontalScroller = NO;
    _scroll.horizontalScrollElasticity = NSScrollElasticityNone;
    _scroll.autohidesScrollers = YES;
    _scroll.borderType = NSNoBorder;
    _grid = [[HubGridView alloc] initWithFrame:NSMakeRect(0, 0, kPanelWidth - 16, kPanelHeight)];
    _grid.controller = self;
    _scroll.documentView = _grid;
    _scroll.scrollerStyle = NSScrollerStyleOverlay;
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(scrollBoundsChanged:)
                                                 name:NSViewBoundsDidChangeNotification
                                               object:_scroll.contentView];
    [_background addSubview:_scroll];

    _emptyLabel = [NSTextField labelWithString:@"把文件或文件夹拖进来，或点右上角 + 添加"];
    _emptyLabel.font = [NSFont systemFontOfSize:12.0];
    _emptyLabel.textColor = HubTextSecondary();
    _emptyLabel.alignment = NSTextAlignmentCenter;
    _emptyLabel.hidden = YES;
    [_background addSubview:_emptyLabel];

    // 拖入提示条：告诉用户这一下会「加引用 / 复制 / 移动」到哪里
    _dropBadge = [[NSView alloc] initWithFrame:NSZeroRect];
    _dropBadge.wantsLayer = YES;
    _dropBadge.layer.cornerRadius = 13.0;
    if ([_dropBadge.layer respondsToSelector:@selector(setCornerCurve:)]) {
        _dropBadge.layer.cornerCurve = kCACornerCurveContinuous;
    }
    // 浅色玻璃上白色文字需要一块压暗的底，否则提示条会「白字压白雾」看不见
    _dropBadge.layer.backgroundColor = [NSColor colorWithWhite:1.0 alpha:0.14].CGColor;
    _dropBadge.layer.borderWidth = 1.0;
    _dropBadge.layer.borderColor = HubAccentTeal().CGColor;
    _dropBadge.hidden = YES;

    _dropLabel = [NSTextField labelWithString:@""];
    _dropLabel.font = [NSFont systemFontOfSize:11.5 weight:NSFontWeightMedium];
    _dropLabel.textColor = HubTextPrimary();
    _dropLabel.alignment = NSTextAlignmentCenter;
    [_dropBadge addSubview:_dropLabel];
    [_background addSubview:_dropBadge];

    _borderLayer = [CAShapeLayer layer];
    _borderLayer.fillColor = nil;
    _borderLayer.strokeColor = nil;   // 同样不画外描边
    _borderLayer.lineWidth = 0.0;
    [_background.layer addSublayer:_borderLayer];

    [self refresh];
    return self;
}

- (NSWindow *)panelWindow {
    return _panel;
}

- (BOOL)isVisible {
    return _panel.isVisible;
}

- (void)refresh {
    if (_panel.isVisible) {
        [self transitionToNewContent];
        return;
    }
    [self reloadContentSync];
    [self updatePanelSize];
    [self layoutForCurrentSize];
    if (!_hasBeenPositioned) {
        [self centerPanelAnimated:NO];
        _hasBeenPositioned = YES;
    } else {
        [self clampPanelIntoVisibleFrame];
    }
    _scroll.alphaValue = 1.0;
}

/// 标签页 + 路径条 + 网格一次性重建（供 refresh / 过渡 / 改图标大小共用）
- (void)reloadContentSync {
    [self rebuildTabs];
    [self updatePathBar];
    _grid.items = [self currentDisplayItems];
    [self refreshDirectoryWatcher];
}

/// 切换工作空间 / 内容变化：先淡出，再把窗口尺寸和位置平滑过渡到新内容，最后阶梯淡入
- (void)transitionToNewContent {
    HubLog(@"transition begin index=%ld items=%lu", (long)Store.shared.currentIndex, (unsigned long)_grid.items.count);
    [_frameTimer invalidate];
    _frameTimer = nil;

    __weak typeof(self) weakSelf = self;
    NSView *scroll = _scroll;
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
        context.duration = 0.10;
        context.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseIn];
        [(NSView *)scroll.animator setAlphaValue:0.0];
    } completionHandler:^{
        HubPanelController *strongSelf = weakSelf;
        if (!strongSelf) { return; }
        [strongSelf reloadContentSync];
        [strongSelf animateToContentSize];
    }];
}

- (void)animateToContentSize {
    // 窗口尺寸一帧到位：动画窗口 frame 会让系统阴影和内容跟不上，
    // 所以用「瞬时改尺寸 + 轻微缩放入场」掩盖跳变，视觉上更跟手。
    NSSize targetSize = [self targetSizeForCurrentContent];
    NSRect currentFrame = _panel.frame;
    NSRect endFrame;
    if (_leftDockMode) {
        if (!_manualGeometry) {
            NSRect visible = [self screenForPanel].visibleFrame;
            _leftBaseY = NSMidY(visible) - targetSize.height / 2.0;
        }
        endFrame = NSMakeRect(_leftTargetX, _leftBaseY, targetSize.width, targetSize.height);
    } else {
        endFrame = NSMakeRect(NSMidX(currentFrame) - targetSize.width / 2.0,
                              NSMidY(currentFrame) - targetSize.height / 2.0,
                              targetSize.width,
                              targetSize.height);
    }
    HubLog(@"resize to %@ from %@", NSStringFromRect(endFrame), NSStringFromRect(currentFrame));
    [_panel setFrame:endFrame display:YES];
    [self layoutForCurrentSize];

    CABasicAnimation *pop = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
    pop.fromValue = @0.985;
    pop.toValue = @1.0;
    pop.duration = 0.2;
    pop.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
    [_background.layer addAnimation:pop forKey:@"contentPop"];

    [self finishContentTransition];
}

- (void)finishContentTransition {
    HubLog(@"finish transition size=%@", NSStringFromSize(_panel.frame.size));
    _scroll.alphaValue = 0.0;
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
        context.duration = 0.14;
        context.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
        [(NSView *)_scroll.animator setAlphaValue:1.0];
    } completionHandler:nil];
    [self animateItemsIn];
}

- (NSRect)centeredFrameForSize:(NSSize)size {
    NSScreen *screen = [self screenForPanel];
    NSRect visible = screen ? screen.visibleFrame : NSMakeRect(0, 0, 1440, 900);
    return NSMakeRect(NSMidX(visible) - size.width / 2.0,
                      NSMidY(visible) - size.height / 2.0,
                      size.width,
                      size.height);
}

- (void)rebuildTabs {
    for (NSView *view in [_tabStack.arrangedSubviews copy]) {
        [_tabStack removeArrangedSubview:view];
        [view removeFromSuperview];
    }
    NSArray<NSMutableDictionary *> *workspaces = Store.shared.workspaces;
    NSInteger current = MIN(MAX(0, Store.shared.currentIndex), (NSInteger)workspaces.count - 1);
    for (NSInteger i = 0; i < (NSInteger)workspaces.count; i++) {
        HubTabButton *tab = [[HubTabButton alloc] initWithTitle:workspaces[i][@"name"]
                                                            tag:i
                                                         target:self
                                                         action:@selector(tabTapped:)];
        tab.selectedTab = (i == current);
        // 工作空间多起来时让标签自己让位，而不是把右侧滑轨挤出去
        [tab setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
        tab.menu = [self tabContextMenuForIndex:i];
        [_tabStack addArrangedSubview:tab];
    }
}

- (NSMenu *)tabContextMenuForIndex:(NSInteger)index {
    NSMenu *menu = [[NSMenu alloc] init];

    NSMenuItem *rename = [[NSMenuItem alloc] initWithTitle:@"重命名…" action:@selector(renameWorkspaceFromMenu:) keyEquivalent:@""];
    rename.tag = index;
    rename.target = self;
    [menu addItem:rename];

    NSMenuItem *add = [[NSMenuItem alloc] initWithTitle:@"添加文件到此处…" action:@selector(addFilesToWorkspaceFromMenu:) keyEquivalent:@""];
    add.tag = index;
    add.target = self;
    [menu addItem:add];

    NSString *folder = nil;
    if (index >= 0 && index < (NSInteger)Store.shared.workspaces.count) {
        NSString *candidate = Store.shared.workspaces[index][@"folder"];
        if ([candidate isKindOfClass:[NSString class]] && candidate.length > 0) { folder = candidate; }
    }
    if (folder) {
        NSMenuItem *reveal = [[NSMenuItem alloc] initWithTitle:@"在访达中显示这个文件夹" action:@selector(revealWorkspaceFolderFromMenu:) keyEquivalent:@""];
        reveal.tag = index;
        reveal.target = self;
        [menu addItem:reveal];
    }

    [menu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *remove = [[NSMenuItem alloc] initWithTitle:@"删除这个分类" action:@selector(deleteWorkspaceFromMenu:) keyEquivalent:@""];
    remove.tag = index;
    remove.target = self;
    remove.enabled = (Store.shared.workspaces.count > 1);
    [menu addItem:remove];

    return menu;
}

- (void)revealWorkspaceFolderFromMenu:(NSMenuItem *)sender {
    NSInteger index = sender.tag;
    if (index < 0 || index >= (NSInteger)Store.shared.workspaces.count) { return; }
    NSString *folder = Store.shared.workspaces[index][@"folder"];
    if (![folder isKindOfClass:[NSString class]] || folder.length == 0) { return; }
    [[NSWorkspace sharedWorkspace] activateFileViewerSelectingURLs:@[[NSURL fileURLWithPath:folder]]];
    [self hide];
}

- (void)refreshContent {
    [self refresh];
}

/// 强制重读当前目录并重排：目录监听偶发漏事件时（例如 App 在别的卷上装好）用手动兜底
- (void)forceRefreshContent {
    [self reloadContentSync];
    [self layoutForCurrentSize];
    _emptyLabel.hidden = (_grid.items.count > 0);
    if (_panel.isVisible) {
        if (!_manualGeometry) { [self updatePanelSize]; }
        [self animateItemsIn];
    }
    HubLog(@"force refresh: %lu items", (unsigned long)_grid.items.count);
}

- (void)scrollBoundsChanged:(NSNotification *)notification {
    [_grid clearHover];
}

- (NSSize)targetSizeForCurrentContent {
    CGFloat sideMargin = 20.0;
    CGFloat topMargin = 18.0;
    CGFloat headerHeight = 30.0;
    CGFloat headerGap = 10.0;
    CGFloat dividerHeight = 1.0;
    CGFloat contentGap = 8.0;
    CGFloat bottomMargin = 16.0;
    BOOL browsing = [self isBrowsing];
    CGFloat pathChrome = browsing ? (kPathBarHeight + kPathBarGap) : 0.0;
    CGFloat chrome = topMargin + headerHeight + headerGap + pathChrome + dividerHeight + contentGap + bottomMargin;

    CGFloat width = Store.shared.preferredWidth;
    if (width <= 0) {
        CGFloat maxWidth = HubMaxPanelWidth();
        NSInteger count = MAX(1, (NSInteger)_grid.items.count);
        CGFloat ideal = kGridPadding * 2.0 + count * (HubItemWidth() + kGridSpacing) - kGridSpacing + 6.0;
        CGFloat maxContent = maxWidth - sideMargin * 2.0;
        width = MAX(kMinPanelWidth, MIN(maxWidth, sideMargin * 2.0 + MIN(ideal, maxContent)));
    }

    CGFloat height = Store.shared.preferredHeight;
    if (height <= 0) {
        _scroll.frame = NSMakeRect(sideMargin, bottomMargin, MAX(10.0, width - sideMargin * 2.0), 140.0);
        [_grid reflowWithWidth:_scroll.contentSize.width];
        CGFloat oneRow = kGridPadding * 2.0 + HubItemHeight();
        height = chrome + MAX(oneRow, _grid.frame.size.height);
    }

    NSScreen *screen = [self screenForPanel];
    CGFloat maxHeight = screen ? NSHeight(screen.visibleFrame) - 80.0 : kPanelHeight;
    return NSMakeSize(MAX(460.0, width), MAX(240.0, MIN(height, maxHeight)));
}

- (void)commitManualFrame {
    NSRect frame = _panel.frame;
    Store.shared.preferredWidth = frame.size.width;
    Store.shared.preferredHeight = frame.size.height;
    [Store.shared save];
    _manualGeometry = YES;
    _anchoredToCorner = NO;
    if (_leftDockMode) {
        _leftTargetX = NSMinX(frame);
        _leftBaseY = NSMinY(frame);
    }
    HubLog(@"manual frame %@", NSStringFromRect(frame));
}

- (void)stripLayerAnimations:(CALayer *)layer {
    if (!layer) { return; }
    [layer removeAllAnimations];
    for (CALayer *child in layer.sublayers) {
        [self stripLayerAnimations:child];
    }
}

- (void)updatePanelSize {
    NSSize size = [self targetSizeForCurrentContent];
    NSRect frame = _panel.frame;
    if (!NSEqualSizes(frame.size, size)) {
        if (_anchoredToCorner) {
            // 左下角浮现态：左下角钉住，只往上/右长
            frame.size = size;
            NSScreen *screen = [self screenForPanel];
            if (screen) {
                NSRect visible = screen.visibleFrame;
                if (NSMaxY(frame) > NSMaxY(visible) - 8.0) {
                    frame.origin.y = MAX(NSMinY(visible) + 8.0, NSMaxY(visible) - 8.0 - size.height);
                }
            }
        } else {
            NSPoint center = NSMakePoint(NSMidX(frame), NSMidY(frame));
            frame.size = size;
            frame.origin = NSMakePoint(center.x - size.width / 2.0, center.y - size.height / 2.0);
        }
        [_panel setFrame:frame display:NO];
    }
}

- (void)layoutForCurrentSize {
    // 拖边缘改尺寸时这里每个事件都跑一次。CALayer 默认吃 0.25s 隐式动画，
    // 不加这个事务，深色底/玻璃层会落后窗口一大截，顶部露出一条没上色的横带。
    [CATransaction begin];
    [CATransaction setDisableActions:YES];

    NSSize size = _panel.frame.size;
    CGFloat w = size.width;
    CGFloat h = size.height;
    CGFloat sideMargin = 20.0;
    CGFloat topMargin = 18.0;
    CGFloat headerHeight = 30.0;
    CGFloat headerGap = 10.0;
    CGFloat dividerHeight = 1.0;
    CGFloat contentGap = 8.0;
    CGFloat bottomMargin = 16.0;
    CGFloat innerWidth = MAX(10.0, w - sideMargin * 2.0);
    BOOL browsing = [self isBrowsing];

    _background.frame = NSMakeRect(0, 0, w, h);
    _tintLayer.frame = _background.bounds;

    _header.frame = NSMakeRect(sideMargin, h - topMargin - headerHeight, innerWidth, headerHeight);
    CGFloat cursorY = h - topMargin - headerHeight - headerGap;
    if (browsing) {
        _pathBar.hidden = NO;
        _pathBar.frame = NSMakeRect(sideMargin, cursorY - kPathBarHeight, innerWidth - 4.0, kPathBarHeight);
        cursorY -= (kPathBarHeight + kPathBarGap);
    } else {
        _pathBar.hidden = YES;
    }
    CGFloat dividerY = cursorY;
    _divider.frame = NSMakeRect(sideMargin, dividerY, innerWidth, dividerHeight);

    _scroll.frame = NSMakeRect(sideMargin, bottomMargin, innerWidth, MAX(10.0, dividerY - contentGap - bottomMargin));
    [_grid reflowWithWidth:_scroll.contentSize.width];
    if (_scroll.contentView.bounds.origin.x != 0.0) {
        [_scroll.contentView setBoundsOrigin:NSMakePoint(0.0, _scroll.contentView.bounds.origin.y)];
    }

    _emptyLabel.stringValue = browsing ? @"这个文件夹是空的" : @"把文件或文件夹拖进来，或点上方 + 新建分类";
    _emptyLabel.frame = NSMakeRect(sideMargin, NSMidY(_scroll.frame) - 10.0, innerWidth, 20.0);
    _emptyLabel.hidden = (_grid.items.count > 0);

    // 拖入提示条：贴底居中
    if (!_dropBadge.hidden) {
        NSSize textSize = [_dropLabel.stringValue sizeWithAttributes:@{ NSFontAttributeName: _dropLabel.font }];
        CGFloat badgeWidth = MIN(innerWidth - 8.0, textSize.width + 26.0);
        CGFloat badgeHeight = 24.0;
        _dropBadge.frame = NSMakeRect(round(NSMidX(_scroll.frame) - badgeWidth / 2.0),
                                      bottomMargin + 10.0,
                                      badgeWidth,
                                      badgeHeight);
        _dropLabel.frame = NSMakeRect(6.0, 4.0, badgeWidth - 12.0, badgeHeight - 8.0);
    }

    _borderLayer.frame = _background.bounds;
    CGFloat radius = kPanelRadius - 0.5;
    CGRect outlineRect = NSRectToCGRect(NSInsetRect(_background.bounds, 0.5, 0.5));
    CGPathRef outline = CGPathCreateWithRoundedRect(outlineRect, radius, radius, NULL);
    _borderLayer.path = outline;
    CGPathRelease(outline);

    _glassLayer.frame = _background.bounds;
    _topSheen.frame = CGRectMake(0, h * 0.52, w, h * 0.48);
    _bottomShade.frame = CGRectMake(0, 0, w, h * 0.34);
    _sweepLayer.frame = _background.bounds;
    _rimLayer.frame = _background.bounds;
    _rimMask.frame = _rimLayer.bounds;

    CGRect rimRect = NSRectToCGRect(NSInsetRect(_background.bounds, 0.75, 0.75));
    CGPathRef rimPath = CGPathCreateWithRoundedRect(rimRect, kPanelRadius - 0.75, kPanelRadius - 0.75, NULL);
    _rimLayer.path = rimPath;
    CGPathRelease(rimPath);

    [CATransaction commit];

    [_panel invalidateCursorRectsForView:_background];
}

- (NSScreen *)screenForPanel {
    // 抽屉已经属于某块屏（多屏各有一个把手）时，别再跟着鼠标满屏跑
    if (_leftDockMode && _pinnedScreen && [[NSScreen screens] containsObject:_pinnedScreen]) {
        return _pinnedScreen;
    }
    NSPoint mouse = [NSEvent mouseLocation];
    for (NSScreen *candidate in [NSScreen screens]) {
        if (NSMouseInRect(mouse, candidate.frame, NO)) { return candidate; }
    }
    return [NSScreen mainScreen] ?: [NSScreen screens].firstObject;
}

- (void)pinToScreen:(NSScreen *)screen {
    // 抽屉已经拉开时又去拉另一块屏的把手：锚点当场搬家，别让抽屉留在旧屏
    if (screen && _leftDockMode && screen != _pinnedScreen) {
        _pinnedScreen = screen;
        NSRect visible = [self screenForPanel].visibleFrame;
        NSSize size = _panel.frame.size;
        _leftTargetX = NSMinX(visible) + 18.0;
        _leftBaseY = NSMidY(visible) - size.height / 2.0;
        [self applyLeftFrame];
        return;
    }
    _pinnedScreen = screen;
}

- (void)resetLeftAnchorForScreenChange {
    [_leftTimer invalidate];
    _leftTimer = nil;
    if (_leftDockMode || _panel.isVisible) {
        _leftDockMode = NO;
        _leftProgress = 0.0;
        [_panel orderOut:nil];
    }
    _pinnedScreen = nil;
    _hasBeenPositioned = NO;
    if (self.onPresentationChange) { self.onPresentationChange(NO); }
}

#pragma mark 左侧把手抽屉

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

- (void)setLeftPullProgress:(CGFloat)progress {
    if (!_leftDockMode) { [self beginLeftPresentation]; }
    _leftProgress = MAX(0.0, MIN(1.0, progress));
    [self applyLeftFrame];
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

- (void)presentLeftDrawer {
    HubLog(@"presentLeftDrawer");
    if (!_leftDockMode || _leftProgress < 0.99) {
        if (!_leftDockMode) { [self beginLeftPresentation]; }
        [self animateLeftToProgress:1.0 duration:0.26];
    }
}

- (void)retractLeftDrawer {
    HubLog(@"retractLeftDrawer");
    if (!_leftDockMode) { return; }
    [self animateLeftToProgress:0.0 duration:0.2];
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

- (void)show {
    HubLog(@"show begin frame=%@", NSStringFromRect(_panel.frame));
    if (_leftDockMode) {
        [_leftTimer invalidate];
        _leftTimer = nil;
        _leftDockMode = NO;
        _leftProgress = 0.0;
    }
    // 快捷键/中键呼出：抽屉跟着鼠标所在的屏，不沿用上次把手的归属
    _pinnedScreen = nil;
    _anchoredToCorner = NO;
    // 每次呼出都回到工作空间顶层，避免上次浏览的目录让人以为丢了分类
    _browsePath = nil;
    [self refresh];
    [_background.layer removeAllAnimations];
    [_tintLayer removeAllAnimations];

    // 左侧小条存在时，面板从小条处拉出并紧贴它；关掉小条才用居中弹窗
    BOOL docked = Store.shared.leftHandleEnabled;
    if (docked) {
        [self beginLeftPresentation];
        [self animateLeftToProgress:1.0 duration:0.24];
    } else {
        _panel.alphaValue = 0.0;
        if (!_hasBeenPositioned) {
            [self centerPanelAnimated:NO];
            _hasBeenPositioned = YES;
        } else {
            [self clampPanelIntoVisibleFrame];
        }
        [_panel makeKeyAndOrderFront:nil];
        [_panel orderFrontRegardless];

        NSWindow *panel = _panel;
        [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
            context.duration = 0.16;
            context.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
            [(NSWindow *)panel.animator setAlphaValue:1.0];
        } completionHandler:nil];
    }

    CATransform3D start = CATransform3DConcat(CATransform3DMakeScale(0.94, 0.94, 1.0),
                                              CATransform3DMakeTranslation(0.0, -14.0, 0.0));
    CASpringAnimation *spring = [CASpringAnimation animationWithKeyPath:@"transform"];
    spring.fromValue = [NSValue valueWithCATransform3D:start];
    spring.toValue = [NSValue valueWithCATransform3D:CATransform3DIdentity];
    spring.mass = 1.0;
    spring.stiffness = 300.0;
    spring.damping = 22.0;
    spring.initialVelocity = 0.0;
    spring.duration = spring.settlingDuration;
    [_background.layer addAnimation:spring forKey:@"panelIn"];

    if (self.onPresentationChange) { self.onPresentationChange(YES); }
    [self playGlassSweep];
    [self animateItemsIn];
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

- (void)hide {
    HubLog(@"hide called visible=%d", _panel.isVisible);
    [self stopDirectoryWatcher];
    if (_leftDockMode) { [self retractLeftDrawer]; return; }
    if (!_panel.isVisible) { return; }

    [_frameTimer invalidate];
    _frameTimer = nil;

    CABasicAnimation *shrink = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
    shrink.fromValue = @1.0;
    shrink.toValue = @0.985;
    shrink.duration = 0.12;
    shrink.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseIn];
    [_background.layer addAnimation:shrink forKey:@"panelOut"];

    NSWindow *panel = _panel;
    __weak typeof(self) weakSelf = self;
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
        context.duration = 0.12;
        context.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseIn];
        [(NSWindow *)panel.animator setAlphaValue:0.0];
    } completionHandler:^{
        HubPanelController *strongSelf = weakSelf;
        if (!strongSelf || !strongSelf->_panel.isVisible) { return; }
        [strongSelf->_panel orderOut:nil];
        strongSelf->_panel.alphaValue = 1.0;
        strongSelf->_scroll.alphaValue = 1.0;
        [strongSelf->_background.layer removeAllAnimations];
        if (strongSelf.onPresentationChange) { strongSelf.onPresentationChange(NO); }
    }];
}

- (void)hideIfVisible {
    if (_panel.isVisible) { [self hide]; }
}

- (void)hidePanel {
    [self hide];
}

#pragma mark 左下角浮现

/// 从屏幕左下角「长」出来：锚定左下角做缩放 + 淡入，配合玻璃扫光
- (void)showFromBottomLeftCorner:(NSScreen *)screen {
    HubLog(@"corner show screen=%@", screen ? NSStringFromRect(screen.frame) : @"nil");
    if (!screen) { [self show]; return; }
    if (_panel.isVisible) { return; }   // 已经开着就不打断

    [_leftTimer invalidate];
    _leftTimer = nil;
    _leftDockMode = NO;
    _leftProgress = 0.0;
    _pinnedScreen = nil;
    _anchoredToCorner = YES;
    _browsePath = nil;
    [self refresh];
    [_background.layer removeAllAnimations];
    [_tintLayer removeAllAnimations];
    [self stripLayerAnimations:_background.layer];

    NSRect visible = screen.visibleFrame;
    NSSize size = [self targetSizeForCurrentContent];
    CGFloat inset = 14.0;
    CGFloat x = NSMinX(visible) + inset;
    CGFloat y = NSMinY(visible) + inset;
    if (y + size.height > NSMaxY(visible) - inset) {
        y = MAX(NSMinY(visible) + inset, NSMaxY(visible) - inset - size.height);
    }
    [_panel setFrame:NSMakeRect(x, y, size.width, size.height) display:NO];
    _hasBeenPositioned = YES;
    _panel.alphaValue = 1.0;
    [_scroll setAlphaValue:1.0];
    [_panel orderFrontRegardless];
    [self layoutForCurrentSize];

    if (self.onPresentationChange) { self.onPresentationChange(YES); }
    [self animateCornerPop];
    [self playGlassSweep];
    [self animateItemsIn];
}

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

- (BOOL)isBrowsing {
    return _browsePath.length > 0;
}

- (NSString *)browsePath {
    return _browsePath;
}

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

- (void)exitBrowseToWorkspace {
    if (![self isBrowsing]) { return; }
    _browsePath = nil;
    [self applyContentChange];
}

- (void)goUpOneLevel {
    if (![self isBrowsing]) { return; }
    NSString *parent = [_browsePath stringByDeletingLastPathComponent];
    NSString *root = [self workspaceRootFolder];
    if (parent.length == 0 || [parent isEqualToString:_browsePath]) {
        [self exitBrowseToWorkspace];
        return;
    }
    if (root.length > 0 && [parent isEqualToString:root]) {
        _browsePath = nil;
        [self applyContentChange];
        return;
    }
    [self enterDirectory:parent];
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

- (void)openItem:(NSDictionary *)item {
    NSString *path = item[@"path"];
    if (![path isKindOfClass:[NSString class]] || path.length == 0) { return; }

    if (HubPathIsBrowsableDirectory(path)) {
        [self enterDirectory:path];
        return;
    }

    NSURL *url = [NSURL fileURLWithPath:path];
    if (![[NSFileManager defaultManager] fileExistsAtPath:path]) {
        NSBeep();
        return;
    }
    [[NSWorkspace sharedWorkspace] openURL:url];
    [self hide];
}

- (void)springLoadPath:(NSString *)path {
    if (path.length == 0) { return; }
    [self enterDirectory:path];
}

- (void)cancelSpringLoad {
    [_springTimer invalidate];
    _springTimer = nil;
    _springPath = nil;
    [_grid clearHover];
}

#pragma mark 工作空间增删

- (void)newWorkspaceTapped:(id)sender {
    NSString *name = [self promptNameWithTitle:@"新建空分类" defaultName:@"新分类" hint:@"建好后可以把文件或文件夹拖进去。"];
    if (name.length == 0) { return; }
    [Store.shared addWorkspaceNamed:name];
    _browsePath = nil;
    if (self.onWorkspaceChange) { self.onWorkspaceChange(Store.shared.currentIndex); }
    [self refresh];
}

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
- (void)newFolderWorkspaceAction:(id)sender {
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.canChooseDirectories = YES;
    panel.canChooseFiles = NO;
    panel.allowsMultipleSelection = NO;
    panel.resolvesAliases = YES;
    panel.prompt = @"作为分类";
    panel.message = @"选一个文件夹，它里面的东西会直接显示在这个分类里";
    panel.directoryURL = [NSURL fileURLWithPath:NSHomeDirectory()];

    // 面板是 nonactivating panel，挂 sheet 会「点了没反应」；
    // 先收起自己的面板，把激活策略临时切回 Regular，用独立窗口形式弹选择器
    BOOL wasVisible = _panel.isVisible;
    if (wasVisible) { [self hide]; }
    [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
    [NSApp activateIgnoringOtherApps:YES];

    __weak typeof(self) weakSelf = self;
    [panel beginWithCompletionHandler:^(NSModalResponse result) {
        HubPanelController *strongSelf = weakSelf;
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        if (!strongSelf) { return; }
        if (result == NSModalResponseOK && panel.URLs.count > 0) {
            NSString *path = panel.URLs.firstObject.URLByStandardizingPath.path;
            [Store.shared addWorkspaceWithFolder:path];
            strongSelf->_browsePath = nil;
            if (strongSelf.onWorkspaceChange) { strongSelf.onWorkspaceChange(Store.shared.currentIndex); }
            [strongSelf refresh];
            [strongSelf show];
            return;
        }
        if (wasVisible) { [strongSelf show]; }
    }];
}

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

#pragma mark - Middle button monitor

@interface MouseTap : NSObject
@property (nonatomic, assign) NSTimeInterval holdDelay;
@property (nonatomic, copy) void (^onHold)(void);
@property (nonatomic, copy) void (^onTap)(void);
@property (nonatomic, copy) void (^onDoubleTapOption)(void);
- (BOOL)start;
- (void)stop;
- (void)reenable;
- (void)beginHold;
- (BOOL)endHold;
+ (BOOL)isTrusted;
+ (void)requestPermission;
@end

@implementation MouseTap {
    CFMachPortRef _tap;
    CFRunLoopSourceRef _source;
    NSTimer *_holdTimer;
    BOOL _pendingDown;
    BOOL _didTrigger;
    CFTimeInterval _optionDownAt;
    CFTimeInterval _lastOptionTapAt;
    BOOL _optionDirty;
}

static CGEventRef wheelTapCallback(CGEventTapProxy proxy, CGEventType type, CGEventRef event, void *refcon) {
    MouseTap *monitor = (__bridge MouseTap *)refcon;

    if (type == kCGEventTapDisabledByTimeout || type == kCGEventTapDisabledByUserInput) {
        [monitor reenable];
        return event;
    }
    if (type == kCGEventFlagsChanged) {
        BOOL optionDown = (CGEventGetFlags(event) & kCGEventFlagMaskAlternate) != 0;
        [monitor handleOptionFlags:optionDown at:CACurrentMediaTime()];
        return event;
    }
    if (type == kCGEventKeyDown || type == kCGEventLeftMouseDown || type == kCGEventRightMouseDown) {
        [monitor noteOtherInput];
        return event;
    }
    if (type != kCGEventOtherMouseDown && type != kCGEventOtherMouseUp) { return event; }
    if (CGEventGetIntegerValueField(event, kCGMouseEventButtonNumber) != 2) { return event; }

    if (type == kCGEventOtherMouseDown) {
        if (!Store.shared.middleClickEnabled) { return event; }
        if (Store.shared.requiresOption && !(CGEventGetFlags(event) & kCGEventFlagMaskAlternate)) {
            return event;
        }
        [monitor beginHold];
        return NULL;
    }
    return [monitor endHold] ? NULL : event;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _holdDelay = 0.28;
    }
    return self;
}

- (void)reenable {
    if (_tap) { CGEventTapEnable(_tap, true); }
}

- (void)handleOptionFlags:(BOOL)down at:(CFTimeInterval)now {
    if (down) {
        _optionDownAt = now;
        _optionDirty = NO;
        return;
    }
    if (_optionDownAt <= 0) { return; }
    BOOL clean = !_optionDirty && (now - _optionDownAt) < 0.45;
    _optionDownAt = 0;
    if (!clean) { return; }

    if (now - _lastOptionTapAt < 0.45) {
        _lastOptionTapAt = 0;
        if (Store.shared.doubleTapOptionEnabled && self.onDoubleTapOption) {
            dispatch_async(dispatch_get_main_queue(), ^{ self.onDoubleTapOption(); });
        }
    } else {
        _lastOptionTapAt = now;
    }
}

- (void)noteOtherInput {
    if (_optionDownAt > 0) { _optionDirty = YES; }
}

- (void)beginHold {
    [_holdTimer invalidate];
    _pendingDown = YES;
    _didTrigger = NO;
    __weak typeof(self) weakSelf = self;
    _holdTimer = [NSTimer timerWithTimeInterval:_holdDelay repeats:NO block:^(NSTimer *timer) {
        MouseTap *strongSelf = weakSelf;
        if (!strongSelf || !strongSelf->_pendingDown || strongSelf->_didTrigger) { return; }
        strongSelf->_didTrigger = YES;
        if (strongSelf.onHold) { strongSelf.onHold(); }
    }];
    [[NSRunLoop mainRunLoop] addTimer:_holdTimer forMode:NSRunLoopCommonModes];
}

- (BOOL)endHold {
    [_holdTimer invalidate];
    _holdTimer = nil;
    if (!_pendingDown) { return NO; }
    _pendingDown = NO;
    BOOL wasLongPress = _didTrigger;
    _didTrigger = NO;
    if (!wasLongPress && self.onTap) { self.onTap(); }
    return YES;
}

- (BOOL)start {
    if (_tap) { return YES; }
    CGEventMask mask = CGEventMaskBit(kCGEventOtherMouseDown) | CGEventMaskBit(kCGEventOtherMouseUp)
        | CGEventMaskBit(kCGEventFlagsChanged) | CGEventMaskBit(kCGEventKeyDown)
        | CGEventMaskBit(kCGEventLeftMouseDown) | CGEventMaskBit(kCGEventRightMouseDown);
    _tap = CGEventTapCreate(kCGSessionEventTap,
                            kCGHeadInsertEventTap,
                            kCGEventTapOptionDefault,
                            mask,
                            wheelTapCallback,
                            (__bridge void *)self);
    if (!_tap) { return NO; }
    _source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, _tap, 0);
    CFRunLoopAddSource(CFRunLoopGetMain(), _source, kCFRunLoopCommonModes);
    CGEventTapEnable(_tap, true);
    return YES;
}

- (void)stop {
    if (_tap) { CGEventTapEnable(_tap, false); }
    if (_source) { CFRunLoopRemoveSource(CFRunLoopGetMain(), _source, kCFRunLoopCommonModes); }
    if (_source) { CFRelease(_source); _source = NULL; }
    if (_tap) { CFRelease(_tap); _tap = NULL; }
}

+ (BOOL)isTrusted {
    return AXIsProcessTrusted();
}

+ (void)requestPermission {
    NSDictionary *options = @{ (__bridge NSString *)kAXTrustedCheckOptionPrompt: @YES };
    AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)options);
    NSURL *url = [NSURL URLWithString:@"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"];
    if (url) { [[NSWorkspace sharedWorkspace] openURL:url]; }
}

@end

#pragma mark - Hot key

@interface HotKeyCenter : NSObject
@property (nonatomic, copy) void (^onTrigger)(void);
- (BOOL)registerWithKeyCode:(UInt32)keyCode modifiers:(UInt32)modifiers;
- (void)unregister;
@end

static OSStatus hotKeyHandler(EventHandlerCallRef nextHandler, EventRef event, void *userData) {
    HotKeyCenter *center = (__bridge HotKeyCenter *)userData;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (center.onTrigger) { center.onTrigger(); }
    });
    return noErr;
}

static BOOL HubKeyIsFunctionKey(UInt32 keyCode) {
    switch (keyCode) {
        case kVK_F1: case kVK_F2: case kVK_F3: case kVK_F4: case kVK_F5: case kVK_F6:
        case kVK_F7: case kVK_F8: case kVK_F9: case kVK_F10: case kVK_F11: case kVK_F12:
        case kVK_F13: case kVK_F14: case kVK_F15: case kVK_F16: case kVK_F17:
        case kVK_F18: case kVK_F19: case kVK_F20:
            return YES;
        default:
            return NO;
    }
}

static NSString *HubKeyName(UInt32 keyCode, NSString *characters) {
    switch (keyCode) {
        case kVK_F1: return @"F1";
        case kVK_F2: return @"F2";
        case kVK_F3: return @"F3";
        case kVK_F4: return @"F4";
        case kVK_F5: return @"F5";
        case kVK_F6: return @"F6";
        case kVK_F7: return @"F7";
        case kVK_F8: return @"F8";
        case kVK_F9: return @"F9";
        case kVK_F10: return @"F10";
        case kVK_F11: return @"F11";
        case kVK_F12: return @"F12";
        case kVK_F13: return @"F13";
        case kVK_F14: return @"F14";
        case kVK_F15: return @"F15";
        case kVK_F16: return @"F16";
        case kVK_F17: return @"F17";
        case kVK_F18: return @"F18";
        case kVK_F19: return @"F19";
        case kVK_F20: return @"F20";
        case kVK_LeftArrow: return @"←";
        case kVK_RightArrow: return @"→";
        case kVK_DownArrow: return @"↓";
        case kVK_UpArrow: return @"↑";
        case kVK_Space: return @"Space";
        case kVK_Return: return @"Return";
        case kVK_Tab: return @"Tab";
        case kVK_Delete: return @"Delete";
        case kVK_Escape: return @"Esc";
        case kVK_Home: return @"Home";
        case kVK_End: return @"End";
        case kVK_PageUp: return @"PageUp";
        case kVK_PageDown: return @"PageDown";
        case kVK_ANSI_Grave: return @"`";
        case kVK_ANSI_Minus: return @"-";
        case kVK_ANSI_Equal: return @"=";
        case kVK_ANSI_LeftBracket: return @"[";
        case kVK_ANSI_RightBracket: return @"]";
        case kVK_ANSI_Backslash: return @"\\";
        case kVK_ANSI_Semicolon: return @";";
        case kVK_ANSI_Quote: return @"'";
        case kVK_ANSI_Comma: return @",";
        case kVK_ANSI_Period: return @".";
        case kVK_ANSI_Slash: return @"/";
        default: break;
    }
    if (characters.length > 0) {
        return characters.uppercaseString;
    }
    return [NSString stringWithFormat:@"#%u", keyCode];
}

static NSString *HubHotKeyDisplayWithName(NSString *name, UInt32 modifiers) {
    NSMutableString *text = [NSMutableString string];
    if (modifiers & controlKey) { [text appendString:@"⌃"]; }
    if (modifiers & optionKey) { [text appendString:@"⌥"]; }
    if (modifiers & shiftKey) { [text appendString:@"⇧"]; }
    if (modifiers & cmdKey) { [text appendString:@"⌘"]; }
    [text appendString:name];
    return text;
}

static NSString *HubHotKeyDisplayString(UInt32 keyCode, UInt32 modifiers) {
    return HubHotKeyDisplayWithName(HubKeyName(keyCode, nil), modifiers);
}

@implementation HotKeyCenter {
    EventHotKeyRef _hotKeyRef;
    EventHandlerRef _handlerRef;
}

- (BOOL)registerWithKeyCode:(UInt32)keyCode modifiers:(UInt32)modifiers {
    [self unregister];

    EventTypeSpec spec = { kEventClassKeyboard, kEventHotKeyPressed };
    OSStatus status = InstallEventHandler(GetApplicationEventTarget(),
                                          hotKeyHandler,
                                          1,
                                          &spec,
                                          (__bridge void *)self,
                                          &_handlerRef);
    if (status != noErr) { return NO; }

    EventHotKeyID hotKeyID = { 'WHUB', 1 };
    status = RegisterEventHotKey(keyCode,
                                 modifiers,
                                 hotKeyID,
                                 GetApplicationEventTarget(),
                                 0,
                                 &_hotKeyRef);
    if (status != noErr) {
        [self unregister];
        return NO;
    }
    return YES;
}

- (void)unregister {
    if (_hotKeyRef) { UnregisterEventHotKey(_hotKeyRef); _hotKeyRef = NULL; }
    if (_handlerRef) { RemoveEventHandler(_handlerRef); _handlerRef = NULL; }
}

@end

#pragma mark - Hot key recorder

@interface HotKeyRecorderView : NSView
@property (nonatomic, assign) UInt32 capturedKeyCode;
@property (nonatomic, assign) UInt32 capturedModifiers;
@property (nonatomic, assign) BOOL hasCapture;
- (void)setInitialKeyCode:(UInt32)keyCode modifiers:(UInt32)modifiers;
@end

@implementation HotKeyRecorderView {
    NSString *_text;
}

- (instancetype)initWithFrame:(NSRect)frameRect {
    self = [super initWithFrame:frameRect];
    if (self) {
        self.wantsLayer = YES;
        self.layer.cornerRadius = 12.0;
        if ([self.layer respondsToSelector:@selector(setCornerCurve:)]) {
            self.layer.cornerCurve = kCACornerCurveContinuous;
        }
        self.layer.borderWidth = 1.0;
        self.layer.borderColor = [NSColor colorWithWhite:1.0 alpha:0.18].CGColor;
        self.layer.backgroundColor = [NSColor colorWithWhite:1.0 alpha:0.06].CGColor;
        _text = @"点击这里，然后按下组合键";
    }
    return self;
}

- (BOOL)acceptsFirstResponder { return YES; }

- (BOOL)becomeFirstResponder {
    if (!self.hasCapture) { _text = @"按下组合键…"; }
    [self setNeedsDisplay:YES];
    return YES;
}

- (void)drawRect:(NSRect)dirtyRect {
    NSFont *font = self.hasCapture ? [NSFont systemFontOfSize:22 weight:NSFontWeightMedium]
                                   : [NSFont systemFontOfSize:12 weight:NSFontWeightRegular];
    NSColor *color = self.hasCapture ? [NSColor labelColor] : [NSColor secondaryLabelColor];
    NSDictionary *attributes = @{ NSFontAttributeName: font, NSForegroundColorAttributeName: color };
    NSSize size = [_text sizeWithAttributes:attributes];
    NSPoint point = NSMakePoint((NSWidth(self.bounds) - size.width) / 2.0,
                                (NSHeight(self.bounds) - size.height) / 2.0);
    [_text drawAtPoint:point withAttributes:attributes];
}

- (void)setInitialKeyCode:(UInt32)keyCode modifiers:(UInt32)modifiers {
    self.capturedKeyCode = keyCode;
    self.capturedModifiers = modifiers;
    self.hasCapture = YES;
    _text = HubHotKeyDisplayString(keyCode, modifiers);
    [self setNeedsDisplay:YES];
}

- (void)mouseDown:(NSEvent *)event {
    [self.window makeFirstResponder:self];
    [self setNeedsDisplay:YES];
}

// ⌘ 组合会先被当作菜单快捷键路由，keyDown 收不到，必须在这里截住
- (BOOL)performKeyEquivalent:(NSEvent *)event {
    if (event.type == NSEventTypeKeyDown) {
        return [self handleKeyEvent:event];
    }
    return [super performKeyEquivalent:event];
}

- (void)keyDown:(NSEvent *)event {
    if (![self handleKeyEvent:event]) {
        [super keyDown:event];
    }
}

- (BOOL)handleKeyEvent:(NSEvent *)event {
    NSUInteger flags = event.modifierFlags & (NSEventModifierFlagCommand | NSEventModifierFlagOption | NSEventModifierFlagControl | NSEventModifierFlagShift);
    if (event.keyCode == kVK_Escape && flags == 0) {
        [NSApp stopModalWithCode:NSModalResponseCancel];
        return YES;
    }
    if ((event.keyCode == kVK_Return || event.keyCode == kVK_ANSI_KeypadEnter) && flags == 0) {
        [NSApp stopModalWithCode:NSModalResponseOK];
        return YES;
    }
    UInt32 carbon = 0;
    if (flags & NSEventModifierFlagCommand) { carbon |= cmdKey; }
    if (flags & NSEventModifierFlagOption) { carbon |= optionKey; }
    if (flags & NSEventModifierFlagControl) { carbon |= controlKey; }
    if (flags & NSEventModifierFlagShift) { carbon |= shiftKey; }

    BOOL functionKey = HubKeyIsFunctionKey((UInt32)event.keyCode);
    if (carbon == 0 && !functionKey) {
        NSBeep();
        _text = @"字母/数字需要修饰键；F 键可单独使用";
        [self setNeedsDisplay:YES];
        return YES;
    }

    self.capturedKeyCode = (UInt32)event.keyCode;
    self.capturedModifiers = carbon;
    self.hasCapture = YES;
    _text = HubHotKeyDisplayWithName(HubKeyName((UInt32)event.keyCode, event.charactersIgnoringModifiers), carbon);
    [self setNeedsDisplay:YES];
    return YES;
}

@end

#pragma mark - 左侧把手视图

typedef struct {
    CGFloat thickness;   // 臂粗
    CGFloat arm;         // 臂长（角 → 末端中心）
    CGFloat box;         // 窗口边长
} HubHandleMetrics;

/// 角标尺寸的唯一口径：绘制与窗口大小都从这里取，只调 scale 就整体缩放
static HubHandleMetrics HubHandleMetricsForScale(CGFloat scale) {
    CGFloat s = MAX(0.7, MIN(1.8, scale));
    HubHandleMetrics m;
    m.thickness = MAX(5.0, round(8.0 * s));
    m.arm = MAX(56.0, round(104.0 * s));
    m.box = m.thickness + m.arm + 8.0;
    return m;
}

@interface LeftHandleView : NSView
@property (nonatomic, copy) void (^onPull)(CGFloat progress);
@property (nonatomic, copy) void (^onCommit)(BOOL open);
/// 单纯点击（没拖动）：由外部按当前呼出方式决定「浮现面板」还是「切换抽屉」
@property (nonatomic, copy) void (^onTap)(void);
@property (nonatomic, copy) BOOL (^isOpenProvider)(void);
/// ⌥ 拖动角标改大小：实时回调新的 scale（0.7…1.8）
@property (nonatomic, copy) void (^onScaleChange)(CGFloat scale);
@property (nonatomic, assign) CGFloat handleScale;
/// 测试专用：强制悬停态，供离屏渲染金标
- (void)setHoveredForTest:(BOOL)hovered;
@end

@implementation LeftHandleView {
    BOOL _hovered;
    NSTrackingArea *_area;
}

- (instancetype)initWithFrame:(NSRect)frameRect {
    self = [super initWithFrame:frameRect];
    if (self) { self.wantsLayer = YES; }
    return self;
}

- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (_area) { [self removeTrackingArea:_area]; }
    _area = [[NSTrackingArea alloc] initWithRect:self.bounds
                                         options:(NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways | NSTrackingInVisibleRect)
                                           owner:self
                                        userInfo:nil];
    [self addTrackingArea:_area];
}

- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }

- (void)setHoveredForTest:(BOOL)hovered {
    _hovered = hovered;
    [self setNeedsDisplay:YES];
}

- (void)mouseEntered:(NSEvent *)event {
    _hovered = YES;
    [self setNeedsDisplay:YES];
}

- (void)mouseExited:(NSEvent *)event {
    _hovered = NO;
    [self setNeedsDisplay:YES];
}

- (void)drawRect:(NSRect)dirtyRect {
    // 左下角的 L 形角标：左臂竖直、下臂水平，圆头圆角，用一条描边路径画出来
    // （两段圆角矩形叠着画会在拐角处叠加出更亮的一块，所以走 stroke 而不是 fill）
    HubHandleMetrics m = HubHandleMetricsForScale(self.handleScale > 0 ? self.handleScale : 1.0);
    CGFloat t = _hovered ? m.thickness + 1.0 : m.thickness;
    CGFloat mid = t / 2.0;                                        // 描边中心压在屏幕边上 → 内外沿贴齐
    CGFloat arm = _hovered ? m.arm + 8.0 : m.arm;

    NSBezierPath *path = [NSBezierPath bezierPath];
    [path moveToPoint:NSMakePoint(mid, arm)];                     // 左臂上端
    [path lineToPoint:NSMakePoint(mid, mid)];                     // 拐角
    [path lineToPoint:NSMakePoint(arm, mid)];                     // 下臂右端
    path.lineCapStyle = NSLineCapStyleRound;
    path.lineJoinStyle = NSLineJoinStyleRound;

    path.lineWidth = t + 1.4;                                     // 垫一层深色描边，浅色墙纸上边缘才立得住
    [[NSColor colorWithWhite:0.0 alpha:(_hovered ? 0.26 : 0.18)] setStroke];
    [path stroke];

    // 实心浅灰（≈#BABABA，和参考小条取色一致）比半透明白更「亮」，压在深色墙纸上也不发灰
    path.lineWidth = t;
    [[NSColor colorWithWhite:(_hovered ? 0.84 : 0.76) alpha:0.99] setStroke];
    [path stroke];
}

- (void)mouseDown:(NSEvent *)event {
    if (event.modifierFlags & NSEventModifierFlagOption) {
        [self resizeByDragging];
        return;
    }
    NSPoint start = [NSEvent mouseLocation];
    BOOL wasOpen = self.isOpenProvider ? self.isOpenProvider() : NO;
    CGFloat base = wasOpen ? 1.0 : 0.0;
    CGFloat travel = 420.0;

    while (YES) {
        NSEvent *next = [self.window nextEventMatchingMask:(NSEventMaskLeftMouseDragged | NSEventMaskLeftMouseUp)];
        if (!next || next.type == NSEventTypeLeftMouseUp) { break; }
        CGFloat dx = [NSEvent mouseLocation].x - start.x;
        CGFloat progress = MAX(0.0, MIN(1.0, base + dx / travel));
        if (self.onPull) { self.onPull(progress); }
    }

    CGFloat dx = [NSEvent mouseLocation].x - start.x;
    BOOL tap = fabs(dx) < 4.0;
    if (tap && self.onTap) { self.onTap(); return; }   // 点击走呼出方式，不进抽屉拖动流程
    BOOL open = tap ? !wasOpen : ((base + dx / travel) > 0.25);
    if (self.onCommit) { self.onCommit(open); }
}

/// ⌥ 拖动改大小：往右上拖变大、往左下拖变小，松手即记住
- (void)resizeByDragging {
    NSPoint start = [NSEvent mouseLocation];
    CGFloat startScale = self.handleScale > 0 ? self.handleScale : 1.0;
    while (YES) {
        NSEvent *next = [self.window nextEventMatchingMask:(NSEventMaskLeftMouseDragged | NSEventMaskLeftMouseUp)];
        if (!next || next.type == NSEventTypeLeftMouseUp) { break; }
        NSPoint now = [NSEvent mouseLocation];
        CGFloat delta = ((now.x - start.x) + (now.y - start.y)) / 240.0;
        if (self.onScaleChange) { self.onScaleChange(startScale + delta); }
    }
}

@end

#pragma mark - App delegate

@interface AppDelegate : NSObject <NSApplicationDelegate>
@end

@interface AppDelegate ()
- (void)addItems;
- (void)rebuildMenu;
- (void)setupStatusItem;
- (void)resetPanelSize;
- (void)editHotKey;
- (void)rebuildLeftHandles;
- (void)startHotCornerWatch;
- (void)applyHandleScale:(CGFloat)scale;
@end

static NSNumber *HubScreenKey(NSScreen *screen) {
    NSNumber *number = screen.deviceDescription[@"NSScreenNumber"];
    return number ?: @(0);
}

@implementation AppDelegate {
    NSStatusItem *_statusItem;
    HubPanelController *_panel;
    MouseTap *_mouseTap;
    HotKeyCenter *_hotKeys;
    NSPanel *_hotKeyPanel;
    HotKeyRecorderView *_hotKeyRecorder;
    // 每块屏一个把手：key 是 NSScreen 的 displayNumber
    NSMutableDictionary<NSNumber *, NSPanel *> *_handlePanels;
    NSMutableDictionary<NSNumber *, LeftHandleView *> *_handleViews;
    id _globalMonitor;
    id _localKeyMonitor;
    id _screenObserver;
    // 左下角触发
    NSTimer *_cornerTimer;
    BOOL _cornerArmed;
    CFTimeInterval _cornerEnteredAt;
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    _panel = [[HubPanelController alloc] init];
    __weak typeof(self) weakSelf = self;
    _panel.onAddRequest = ^{ [weakSelf addItems]; };
    _panel.onWorkspaceChange = ^(NSInteger index) { [weakSelf rebuildMenu]; };
    _panel.onPresentationChange = ^(BOOL shown) {
        AppDelegate *strongSelf = weakSelf;
        [strongSelf showHandles:!shown animated:YES];
    };

    _mouseTap = [[MouseTap alloc] init];
    _mouseTap.onHold = ^{
        AppDelegate *strongSelf = weakSelf;
        [strongSelf->_panel show];
    };
    _mouseTap.onTap = ^{
        AppDelegate *strongSelf = weakSelf;
        [strongSelf->_panel hideIfVisible];
    };
    _mouseTap.onDoubleTapOption = ^{
        AppDelegate *strongSelf = weakSelf;
        if (strongSelf->_panel.isVisible) { [strongSelf->_panel hide]; } else { [strongSelf->_panel show]; }
    };
    BOOL tapStarted = [_mouseTap start];

    _hotKeys = [[HotKeyCenter alloc] init];
    _hotKeys.onTrigger = ^{
        AppDelegate *strongSelf = weakSelf;
        if (!strongSelf) { return; }
        if (strongSelf->_panel.isVisible) { [strongSelf->_panel hide]; } else { [strongSelf->_panel show]; }
    };
    [_hotKeys registerWithKeyCode:Store.shared.hotKeyCode modifiers:Store.shared.hotKeyModifiers];

    [self setupStatusItem];
    [self setupLeftHandle];
    [self startHotCornerWatch];

    // /tmp/holdergent-nohide 存在时不装「点外面即收起」，方便截图/联调
    if (![[NSFileManager defaultManager] fileExistsAtPath:@"/tmp/holdergent-nohide"]) {
        _globalMonitor = [NSEvent addGlobalMonitorForEventsMatchingMask:(NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown | NSEventMaskOtherMouseDown)
                                                               handler:^(NSEvent *event) {
            AppDelegate *strongSelf = weakSelf;
            if (!strongSelf) { return; }
            // 点角标本身不算「点外面」：面板刚从角落浮现时，角标区域可能落在面板
            // 左边界之外（面板 x=14，角标 x=0..120），全局监听会和角标的 mouseDown
            // 抢同一次点击，导致刚弹出就被 hideIfVisible 收掉。
            NSPoint point = [NSEvent mouseLocation];
            for (NSPanel *handlePanel in strongSelf->_handlePanels.allValues) {
                if (NSPointInRect(point, handlePanel.frame)) { return; }
            }
            [strongSelf->_panel hideIfVisible];
        }];
    }

    _localKeyMonitor = [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown handler:^NSEvent *(NSEvent *event) {
        AppDelegate *strongSelf = weakSelf;
        HubPanelController *panel = strongSelf->_panel;
        if (!panel) { return event; }
        // Esc：先退出浏览层，已经在顶层才关面板
        if (event.keyCode == 53) {
            if ([panel isBrowsing]) {
                [panel exitBrowseToWorkspace];
            } else {
                [panel hide];
            }
            return nil;
        }
        // ⌫ / ←：返回上一级
        if (event.keyCode == 51 || (event.keyCode == 123 && [panel isBrowsing])) {
            if ([panel isBrowsing]) {
                [panel goUpOneLevel];
                return nil;
            }
        }
        return event;
    }];

    BOOL demoMode = [[[NSProcessInfo processInfo] arguments] containsObject:@"--demo"]
        || [[NSFileManager defaultManager] fileExistsAtPath:@"/tmp/holdergent-demo"];
    BOOL quietMode = [[NSFileManager defaultManager] fileExistsAtPath:@"/tmp/holdergent-quiet"];
    // 只有真开了「滚轴中键呼出」才值得为权限弹窗打扰；快捷键和菜单栏都不需要辅助功能
    if (Store.shared.middleClickEnabled && ![MouseTap isTrusted] && !demoMode && !quietMode) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self promptAccessibility:tapStarted];
        });
    }

    if ([[NSFileManager defaultManager] fileExistsAtPath:@"/tmp/holdergent-hotkey-demo"]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            AppDelegate *strongSelf = weakSelf;
            [strongSelf editHotKey];
        });
    }

    // 截图/联调辅助：/tmp/holdergent-open 存在则启动即呼出；/tmp/holdergent-browse 内容为要进入的目录
    if ([[NSFileManager defaultManager] fileExistsAtPath:@"/tmp/holdergent-open"]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            AppDelegate *strongSelf = weakSelf;
            [strongSelf->_panel show];
            NSString *browse = [NSString stringWithContentsOfFile:@"/tmp/holdergent-browse" encoding:NSUTF8StringEncoding error:NULL];
            browse = [browse stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if (browse.length > 0) {
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    AppDelegate *inner = weakSelf;
                    [inner->_panel springLoadPath:browse];
                });
            }
        });
    }
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender {
    return NO;
}

- (void)setupStatusItem {
    _statusItem = [[NSStatusBar systemStatusBar] statusItemWithLength:NSVariableStatusItemLength];
    NSImage *image = [NSImage imageWithSystemSymbolName:@"circle.grid.2x2.fill" accessibilityDescription:@"HolderGent"];
    image.template = YES;
    _statusItem.button.image = image;
    [self rebuildMenu];
}

- (void)rebuildMenu {
    NSMenu *menu = [[NSMenu alloc] init];

    NSMenuItem *open = [[NSMenuItem alloc] initWithTitle:@"呼出面板" action:@selector(togglePanel:) keyEquivalent:[self storedHotKeyEquivalent]];
    open.keyEquivalentModifierMask = [self storedHotKeyModifierFlags];
    open.target = self;
    [menu addItem:open];

    NSMenuItem *editHotKey = [[NSMenuItem alloc] initWithTitle:@"设置呼出快捷键…" action:@selector(editHotKey) keyEquivalent:@""];
    editHotKey.target = self;
    [menu addItem:editHotKey];

    [menu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *workspaceRoot = [[NSMenuItem alloc] initWithTitle:@"工作空间" action:nil keyEquivalent:@""];
    NSMenu *workspaceMenu = [[NSMenu alloc] init];
    NSArray<NSMutableDictionary *> *workspaces = Store.shared.workspaces;
    for (NSInteger i = 0; i < (NSInteger)workspaces.count; i++) {
        NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:workspaces[i][@"name"] action:@selector(selectWorkspace:) keyEquivalent:@""];
        item.tag = i;
        item.state = (i == Store.shared.currentIndex) ? NSControlStateValueOn : NSControlStateValueOff;
        item.target = self;
        [workspaceMenu addItem:item];
    }
    workspaceRoot.submenu = workspaceMenu;
    [menu addItem:workspaceRoot];

    NSMenuItem *newFolderWorkspace = [[NSMenuItem alloc] initWithTitle:@"用现有文件夹新建分类…" action:@selector(newFolderWorkspaceAction:) keyEquivalent:@""];
    newFolderWorkspace.target = _panel;
    [menu addItem:newFolderWorkspace];

    NSMenuItem *newWorkspace = [[NSMenuItem alloc] initWithTitle:@"新建空分类…" action:@selector(newWorkspaceTapped:) keyEquivalent:@""];
    newWorkspace.target = _panel;
    [menu addItem:newWorkspace];

    NSMenuItem *sizeRoot = [[NSMenuItem alloc] initWithTitle:@"图标大小" action:nil keyEquivalent:@""];
    NSMenu *sizeMenu = [[NSMenu alloc] init];
    NSArray *presets = @[@[@0.8, @"小"], @[@1.0, @"标准"], @[@1.25, @"大"], @[@1.5, @"特大"]];
    for (NSArray *pair in presets) {
        CGFloat value = [pair[0] doubleValue];
        NSMenuItem *entry = [[NSMenuItem alloc] initWithTitle:pair[1] action:@selector(setIconScalePreset:) keyEquivalent:@""];
        entry.tag = (NSInteger)llround(value * 100.0);
        entry.state = (fabs(Store.shared.iconScale - value) < 0.04) ? NSControlStateValueOn : NSControlStateValueOff;
        entry.target = self;
        [sizeMenu addItem:entry];
    }
    sizeRoot.submenu = sizeMenu;
    [menu addItem:sizeRoot];

    NSMenuItem *add = [[NSMenuItem alloc] initWithTitle:@"添加文件或文件夹…" action:@selector(addItems) keyEquivalent:@""];
    add.target = self;
    [menu addItem:add];

    NSMenuItem *refresh = [[NSMenuItem alloc] initWithTitle:@"刷新当前分类" action:@selector(forceRefreshContent) keyEquivalent:@"r"];
    refresh.target = _panel;
    [menu addItem:refresh];

    NSMenuItem *clear = [[NSMenuItem alloc] initWithTitle:@"清空当前工作空间" action:@selector(clearWorkspace) keyEquivalent:@""];
    clear.target = self;
    [menu addItem:clear];

    NSMenuItem *autoSize = [[NSMenuItem alloc] initWithTitle:@"自动适配内容大小" action:@selector(resetPanelSize) keyEquivalent:@""];
    autoSize.target = self;
    [menu addItem:autoSize];

    [menu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *middle = [[NSMenuItem alloc] initWithTitle:@"长按滚轴中键呼出" action:@selector(toggleMiddleClick) keyEquivalent:@""];
    middle.state = Store.shared.middleClickEnabled ? NSControlStateValueOn : NSControlStateValueOff;
    middle.target = self;
    [menu addItem:middle];

    NSMenuItem *handleItem = [[NSMenuItem alloc] initWithTitle:@"左侧把手（拖出抽屉）" action:@selector(toggleLeftHandle) keyEquivalent:@""];
    handleItem.state = Store.shared.leftHandleEnabled ? NSControlStateValueOn : NSControlStateValueOff;
    handleItem.target = self;
    [menu addItem:handleItem];

    NSMenuItem *handleScaleRoot = [[NSMenuItem alloc] initWithTitle:@"角标大小（也可 ⌥ 拖角标）" action:nil keyEquivalent:@""];
    NSMenu *handleScaleMenu = [[NSMenu alloc] init];
    NSArray *handlePresets = @[@[@0.8, @"小"], @[@1.0, @"标准"], @[@1.25, @"大"], @[@1.5, @"特大"]];
    for (NSArray *pair in handlePresets) {
        CGFloat value = [pair[0] doubleValue];
        NSMenuItem *entry = [[NSMenuItem alloc] initWithTitle:pair[1] action:@selector(setHandleScalePreset:) keyEquivalent:@""];
        entry.tag = (NSInteger)llround(value * 100.0);
        entry.state = (fabs(Store.shared.handleScale - value) < 0.06) ? NSControlStateValueOn : NSControlStateValueOff;
        entry.target = self;
        [handleScaleMenu addItem:entry];
    }
    handleScaleRoot.submenu = handleScaleMenu;
    [menu addItem:handleScaleRoot];

    NSMenuItem *activationRoot = [[NSMenuItem alloc] initWithTitle:@"左下角呼出方式（点角标 / 触发角）" action:nil keyEquivalent:@""];
    NSMenu *activationMenu = [[NSMenu alloc] init];
    NSArray *activationModes = @[@[@0, @"点击左下角 L 形角标"], @[@1, @"鼠标滑到左下角（触发角）"]];
    for (NSArray *pair in activationModes) {
        NSInteger mode = [pair[0] integerValue];
        NSMenuItem *entry = [[NSMenuItem alloc] initWithTitle:pair[1] action:@selector(setCornerActivationMode:) keyEquivalent:@""];
        entry.tag = mode;
        entry.state = (Store.shared.cornerActivationMode == mode) ? NSControlStateValueOn : NSControlStateValueOff;
        entry.target = self;
        [activationMenu addItem:entry];
    }
    activationRoot.submenu = activationMenu;
    [menu addItem:activationRoot];

    NSMenuItem *doubleTap = [[NSMenuItem alloc] initWithTitle:@"双击 ⌥ 呼出（无需组合键）" action:@selector(toggleDoubleTapOption) keyEquivalent:@""];
    doubleTap.state = Store.shared.doubleTapOptionEnabled ? NSControlStateValueOn : NSControlStateValueOff;
    doubleTap.target = self;
    [menu addItem:doubleTap];

    NSMenuItem *option = [[NSMenuItem alloc] initWithTitle:@"仅按住 ⌥ 时中键生效" action:@selector(toggleRequiresOption) keyEquivalent:@""];
    option.state = Store.shared.requiresOption ? NSControlStateValueOn : NSControlStateValueOff;
    option.target = self;
    [menu addItem:option];

    [menu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *permission = [[NSMenuItem alloc] initWithTitle:@"辅助功能权限…" action:@selector(openAccessibility) keyEquivalent:@""];
    permission.target = self;
    [menu addItem:permission];

    NSMenuItem *reveal = [[NSMenuItem alloc] initWithTitle:@"打开数据文件位置" action:@selector(revealStore) keyEquivalent:@""];
    reveal.target = self;
    [menu addItem:reveal];

    [menu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *quit = [[NSMenuItem alloc] initWithTitle:@"退出 HolderGent" action:@selector(quit) keyEquivalent:@"q"];
    quit.target = self;
    [menu addItem:quit];

    _statusItem.menu = menu;
}

- (void)setupLeftHandle {
    _handlePanels = [NSMutableDictionary dictionary];
    _handleViews = [NSMutableDictionary dictionary];
    [self rebuildLeftHandles];

    // 插拔显示器 / 改分辨率 / 换主屏后，把手跟着新排列重铺
    __weak typeof(self) weakSelf = self;
    _screenObserver = [[NSNotificationCenter defaultCenter] addObserverForName:NSApplicationDidChangeScreenParametersNotification
                                                                      object:nil
                                                                       queue:[NSOperationQueue mainQueue]
                                                                  usingBlock:^(NSNotification *note) {
        AppDelegate *strongSelf = weakSelf;
        if (!strongSelf) { return; }
        [strongSelf->_panel resetLeftAnchorForScreenChange];
        [strongSelf rebuildLeftHandles];
    }];
}

- (NSRect)handleFrameForScreen:(NSScreen *)screen {
    NSRect frame = screen ? screen.frame : NSMakeRect(0, 0, 1440, 900);
    // L 形角标紧贴所在屏的**物理左下角**（visibleFrame 会被 Dock 预留区顶上去 46pt）
    HubHandleMetrics m = HubHandleMetricsForScale(Store.shared.handleScale);
    return NSMakeRect(NSMinX(frame), NSMinY(frame), m.box, m.box);
}

/// 一块屏一个把手：谁被拉，抽屉就从谁的屏上出来
- (void)buildLeftHandleForScreen:(NSScreen *)screen {
    NSPanel *handlePanel = [[NSPanel alloc] initWithContentRect:[self handleFrameForScreen:screen]
                                                      styleMask:NSWindowStyleMaskBorderless
                                                        backing:NSBackingStoreBuffered
                                                          defer:NO];
    handlePanel.opaque = NO;
    handlePanel.backgroundColor = NSColor.clearColor;
    handlePanel.hasShadow = NO;
    handlePanel.level = NSStatusWindowLevel;
    handlePanel.hidesOnDeactivate = NO;
    handlePanel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces
        | NSWindowCollectionBehaviorFullScreenAuxiliary
        | NSWindowCollectionBehaviorStationary;
    handlePanel.ignoresMouseEvents = !Store.shared.leftHandleEnabled;

    __weak typeof(self) weakSelf = self;
    __weak NSScreen *weakScreen = screen;
    HubHandleMetrics metrics = HubHandleMetricsForScale(Store.shared.handleScale);
    LeftHandleView *view = [[LeftHandleView alloc] initWithFrame:NSMakeRect(0, 0, metrics.box, metrics.box)];
    view.handleScale = Store.shared.handleScale;
    view.onScaleChange = ^(CGFloat scale) {
        AppDelegate *strongSelf = weakSelf;
        if (strongSelf) { [strongSelf applyHandleScale:scale]; }
    };
    view.onPull = ^(CGFloat progress) {
        AppDelegate *strongSelf = weakSelf;
        if (!strongSelf) { return; }
        if (progress <= 0.001 && !strongSelf->_panel.isLeftDocked) { return; }
        [strongSelf->_panel pinToScreen:weakScreen];
        [strongSelf->_panel setLeftPullProgress:progress];
    };
    view.onTap = ^{
        AppDelegate *strongSelf = weakSelf;
        if (!strongSelf) { return; }
        if (Store.shared.cornerActivationMode == 0) {
            // 点击呼出：从这块屏的左下角浮现；已经开着就收起
            if (strongSelf->_panel.isVisible) { [strongSelf->_panel hidePanel]; }
            else { [strongSelf->_panel showFromBottomLeftCorner:weakScreen]; }
        } else {
            // 触发角模式：点角标仍按原来的方式切换抽屉
            [strongSelf->_panel pinToScreen:weakScreen];
            if (strongSelf->_panel.isLeftDocked) { [strongSelf->_panel retractLeftDrawer]; }
            else { [strongSelf->_panel presentLeftDrawer]; }
        }
    };
    view.onCommit = ^(BOOL open) {
        AppDelegate *strongSelf = weakSelf;
        if (!strongSelf) { return; }
        [strongSelf->_panel pinToScreen:weakScreen];
        if (open) { [strongSelf->_panel presentLeftDrawer]; }
        else { [strongSelf->_panel retractLeftDrawer]; }
    };
    view.isOpenProvider = ^BOOL {
        AppDelegate *strongSelf = weakSelf;
        return strongSelf ? strongSelf->_panel.isLeftDocked : NO;
    };
    handlePanel.contentView = view;

    NSNumber *key = HubScreenKey(screen);
    _handlePanels[key] = handlePanel;
    _handleViews[key] = view;

    if (Store.shared.leftHandleEnabled) {
        [handlePanel orderFrontRegardless];
    }
}

/// 角标缩放：改 store 后把所有屏的把手窗口按新尺寸重排（左下角不动）
- (void)applyHandleScale:(CGFloat)scale {
    CGFloat clamped = MAX(0.7, MIN(1.8, scale));
    if (fabs(clamped - Store.shared.handleScale) < 0.005) { return; }
    Store.shared.handleScale = clamped;
    [Store.shared save];
    HubHandleMetrics m = HubHandleMetricsForScale(clamped);
    for (NSScreen *screen in [NSScreen screens]) {
        NSNumber *key = HubScreenKey(screen);
        NSPanel *handlePanel = _handlePanels[key];
        LeftHandleView *view = _handleViews[key];
        if (!handlePanel || !view) { continue; }
        view.handleScale = clamped;
        [view setFrame:NSMakeRect(0, 0, m.box, m.box)];
        [handlePanel setFrame:[self handleFrameForScreen:screen] display:YES];
        [view setNeedsDisplay:YES];
    }
}

- (void)setHandleScalePreset:(NSMenuItem *)sender {
    [self applyHandleScale:sender.tag / 100.0];
    [self rebuildMenu];
}

- (void)rebuildLeftHandles {
    if (!_handlePanels) { _handlePanels = [NSMutableDictionary dictionary]; }
    if (!_handleViews) { _handleViews = [NSMutableDictionary dictionary]; }
    for (NSNumber *key in _handlePanels.allKeys) {
        NSPanel *old = _handlePanels[key];
        old.contentView = nil;
        [old orderOut:nil];
    }
    [_handlePanels removeAllObjects];
    [_handleViews removeAllObjects];

    for (NSScreen *screen in [NSScreen screens]) {
        [self buildLeftHandleForScreen:screen];
    }
}

/// 面板出现时把 L 形角标淡出（它正好压在面板左下角上），收起时再淡回来
- (void)showHandles:(BOOL)visible animated:(BOOL)animated {
    BOOL interactive = visible && Store.shared.leftHandleEnabled;
    for (NSNumber *key in _handlePanels.allKeys) {
        NSPanel *handlePanel = _handlePanels[key];
        handlePanel.ignoresMouseEvents = !interactive;
        if (animated) {
            [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
                context.duration = 0.12;
                [(NSWindow *)handlePanel.animator setAlphaValue:(visible ? 1.0 : 0.0)];
            } completionHandler:nil];
        } else {
            handlePanel.alphaValue = (visible ? 1.0 : 0.0);
        }
    }
}

- (void)toggleLeftHandle {
    Store.shared.leftHandleEnabled = !Store.shared.leftHandleEnabled;
    [Store.shared save];
    BOOL on = Store.shared.leftHandleEnabled;
    for (NSNumber *key in _handlePanels.allKeys) {
        NSPanel *handlePanel = _handlePanels[key];
        handlePanel.ignoresMouseEvents = !on;
        _handleViews[key].hidden = !on;
        handlePanel.alphaValue = (on ? 1.0 : 0.0);
        if (on) { [handlePanel orderFrontRegardless]; }
    }
    if (!on) {
        [_panel retractLeftDrawer];
        for (NSPanel *handlePanel in _handlePanels.allValues) { [handlePanel orderOut:nil]; }
    }
    [self rebuildMenu];
}

#pragma mark 左下角触发（触发角）

static const CGFloat kHotCornerSize = 6.0;      // 角内判定范围（pt）
static const CFTimeInterval kHotCornerDwell = 0.18;  // 停留多久才算「到角」

- (void)startHotCornerWatch {
    [_cornerTimer invalidate];
    __weak typeof(self) weakSelf = self;
    // 用轮询而不是全局事件监听：不需要额外权限，也不受「面板不可激活」影响
    _cornerTimer = [NSTimer timerWithTimeInterval:0.08 repeats:YES block:^(NSTimer *timer) {
        [weakSelf checkHotCorner];
    }];
    [[NSRunLoop mainRunLoop] addTimer:_cornerTimer forMode:NSRunLoopCommonModes];
}

/// 鼠标点落在哪块屏的左下角（每块屏各有一个左下角）
- (NSScreen *)screenForBottomLeftCorner:(NSPoint)point {
    for (NSScreen *screen in [NSScreen screens]) {
        NSRect frame = screen.frame;
        if (point.x >= NSMinX(frame) && point.x <= NSMinX(frame) + kHotCornerSize &&
            point.y >= NSMinY(frame) && point.y <= NSMinY(frame) + kHotCornerSize) {
            return screen;
        }
    }
    return nil;
}

- (void)checkHotCorner {
    // 呼出方式二选一：只有选了「触发角」才响应鼠标滑入左下角
    if (Store.shared.cornerActivationMode != 1) {
        _cornerArmed = YES;
        _cornerEnteredAt = 0;
        return;
    }
    NSPoint mouse = [NSEvent mouseLocation];
    NSScreen *corner = [self screenForBottomLeftCorner:mouse];
    // 拖着窗口/文件路过角落不算；离开角落后重新武装，停在角里只弹一次
    if (!corner || [NSEvent pressedMouseButtons] != 0) {
        _cornerArmed = YES;
        _cornerEnteredAt = 0;
        return;
    }
    if (!_cornerArmed) { return; }
    CFTimeInterval now = CACurrentMediaTime();
    if (_cornerEnteredAt <= 0) { _cornerEnteredAt = now; return; }
    if (now - _cornerEnteredAt < kHotCornerDwell) { return; }

    _cornerArmed = NO;
    _cornerEnteredAt = 0;
    HubLog(@"hot corner -> %@", NSStringFromRect(corner.frame));
    [_panel showFromBottomLeftCorner:corner];
}

- (void)setCornerActivationMode:(NSMenuItem *)sender {
    NSInteger mode = sender.tag;
    if (mode != 0 && mode != 1) { return; }
    Store.shared.cornerActivationMode = mode;
    Store.shared.hotCornerEnabled = (mode == 1);   // 老字段跟着走，保持 store 自洽
    [Store.shared save];
    _cornerEnteredAt = 0;
    _cornerArmed = YES;
    [self rebuildMenu];
}

- (void)promptAccessibility:(BOOL)tapStarted {
    NSAlert *alert = [[NSAlert alloc] init];
    alert.messageText = tapStarted ? @"中键监听已启动" : @"需要辅助功能权限才能监听滚轴中键";
    alert.informativeText = @"在「系统设置 → 隐私与安全性 → 辅助功能」中勾选 HolderGent，然后重新打开本应用。\n快捷键 ⌥⌘↓ 不需要该权限即可使用。";
    [alert addButtonWithTitle:@"打开系统设置"];
    [alert addButtonWithTitle:@"稍后"];
    [NSApp activateIgnoringOtherApps:YES];
    if ([alert runModal] == NSAlertFirstButtonReturn) {
        [MouseTap requestPermission];
    }
}

- (NSString *)storedHotKeyEquivalent {
    switch (Store.shared.hotKeyCode) {
        case kVK_LeftArrow: return [NSString stringWithFormat:@"%C", (unichar)NSLeftArrowFunctionKey];
        case kVK_RightArrow: return [NSString stringWithFormat:@"%C", (unichar)NSRightArrowFunctionKey];
        case kVK_UpArrow: return [NSString stringWithFormat:@"%C", (unichar)NSUpArrowFunctionKey];
        case kVK_DownArrow: return [NSString stringWithFormat:@"%C", (unichar)NSDownArrowFunctionKey];
        case kVK_Space: return @" ";
        case kVK_Return: return @"\r";
        default: return @"";
    }
}

- (NSEventModifierFlags)storedHotKeyModifierFlags {
    UInt32 modifiers = Store.shared.hotKeyModifiers;
    NSEventModifierFlags flags = 0;
    if (modifiers & cmdKey) { flags |= NSEventModifierFlagCommand; }
    if (modifiers & optionKey) { flags |= NSEventModifierFlagOption; }
    if (modifiers & controlKey) { flags |= NSEventModifierFlagControl; }
    if (modifiers & shiftKey) { flags |= NSEventModifierFlagShift; }
    return flags;
}

- (void)editHotKey {
    if (_hotKeyPanel) { return; }

    NSPanel *panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 380, 196)
                                                styleMask:NSWindowStyleMaskTitled
                                                  backing:NSBackingStoreBuffered
                                                    defer:NO];
    panel.title = @"设置呼出快捷键";
    panel.level = NSFloatingWindowLevel;
    panel.releasedWhenClosed = NO;

    NSView *content = panel.contentView;

    NSTextField *title = [NSTextField labelWithString:@"按下新的组合键"];
    title.font = [NSFont systemFontOfSize:12.0 weight:NSFontWeightMedium];
    title.frame = NSMakeRect(24, 138, 332, 18);
    [content addSubview:title];

    HotKeyRecorderView *recorder = [[HotKeyRecorderView alloc] initWithFrame:NSMakeRect(24, 74, 332, 54)];
    [recorder setInitialKeyCode:Store.shared.hotKeyCode modifiers:Store.shared.hotKeyModifiers];
    [content addSubview:recorder];

    NSTextField *note = [NSTextField labelWithString:[NSString stringWithFormat:@"当前：%@　　F 键可单独用，字母需带 ⌃⌥⇧⌘",
                                                      HubHotKeyDisplayString(Store.shared.hotKeyCode, Store.shared.hotKeyModifiers)]];
    note.font = [NSFont systemFontOfSize:11.0];
    note.textColor = [NSColor secondaryLabelColor];
    note.frame = NSMakeRect(24, 48, 332, 16);
    [content addSubview:note];

    NSButton *cancel = [NSButton buttonWithTitle:@"取消" target:self action:@selector(cancelHotKeyEdit:)];
    cancel.frame = NSMakeRect(212, 12, 72, 26);
    [content addSubview:cancel];

    NSButton *save = [NSButton buttonWithTitle:@"保存" target:self action:@selector(commitHotKeyEdit:)];
    save.frame = NSMakeRect(292, 12, 64, 26);
    save.keyEquivalent = @"\r";
    [content addSubview:save];

    _hotKeyPanel = panel;
    _hotKeyRecorder = recorder;

    [NSApp activateIgnoringOtherApps:YES];
    [panel center];
    [panel makeKeyAndOrderFront:nil];
    [panel orderFrontRegardless];
    [panel makeFirstResponder:recorder];
    HubLog(@"hotkey dialog key=%d", panel.isKeyWindow);

    NSModalResponse response = [NSApp runModalForWindow:panel];
    [panel orderOut:nil];

    if (response == NSModalResponseOK && recorder.hasCapture) {
        UInt32 keyCode = recorder.capturedKeyCode;
        UInt32 modifiers = recorder.capturedModifiers;
        if (keyCode != 0 && modifiers != 0) {
            Store.shared.hotKeyCode = keyCode;
            Store.shared.hotKeyModifiers = modifiers;
            [Store.shared save];
            if (![_hotKeys registerWithKeyCode:keyCode modifiers:modifiers]) {
                NSBeep();
                NSAlert *alert = [[NSAlert alloc] init];
                alert.messageText = @"这个组合键被系统或其他应用占用了";
                alert.informativeText = @"换一个组合键试试。";
                [alert runModal];
            }
            [self rebuildMenu];
        }
    }

    _hotKeyPanel = nil;
    _hotKeyRecorder = nil;
}

- (void)cancelHotKeyEdit:(id)sender {
    [NSApp stopModalWithCode:NSModalResponseCancel];
}

- (void)commitHotKeyEdit:(id)sender {
    [NSApp stopModalWithCode:NSModalResponseOK];
}

- (void)togglePanel:(id)sender {
    if (_panel.isVisible) { [_panel hide]; } else { [_panel show]; }
}

- (void)selectWorkspace:(NSMenuItem *)sender {
    Store.shared.currentIndex = sender.tag;
    [Store.shared save];
    [_panel refresh];
    [self rebuildMenu];
}

- (void)newWorkspaceFromMenu:(id)sender {
    [_panel newWorkspaceTapped:nil];
}

- (void)setIconScalePreset:(NSMenuItem *)sender {
    Store.shared.iconScale = sender.tag / 100.0;
    [Store.shared save];
    [_panel refresh];
    [self rebuildMenu];
}

- (void)addItems {
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.allowsMultipleSelection = YES;
    panel.canChooseDirectories = YES;
    panel.canChooseFiles = YES;
    panel.resolvesAliases = YES;
    panel.treatsFilePackagesAsDirectories = NO;
    panel.prompt = @"添加";
    panel.directoryURL = [NSURL fileURLWithPath:NSHomeDirectory()];
    // 打开对话框前锁定目标工作空间，避免对话框期间切页或多实例导致写错页
    NSInteger targetIndex = Store.shared.currentIndex;
    BOOL wasVisible = _panel.isVisible;
    // 收起自己的 nonactivating 面板再弹选择器：挂 sheet 在它身上会「点了没反应」
    if (wasVisible) { [_panel hide]; }
    [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
    [NSApp activateIgnoringOtherApps:YES];

    void (^finish)(NSModalResponse) = ^(NSModalResponse result) {
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        if (result == NSModalResponseOK) {
            [Store.shared addURLs:panel.URLs toIndex:targetIndex];
            Store.shared.currentIndex = targetIndex;
            [Store.shared save];
            [_panel refresh];
        }
        if (wasVisible) { [_panel show]; }
    };

    [panel beginWithCompletionHandler:finish];
}

- (void)clearWorkspace {
    [Store.shared clearCurrent];
    [_panel refresh];
}

- (void)resetPanelSize {
    Store.shared.preferredWidth = 0;
    Store.shared.preferredHeight = 0;
    [Store.shared save];
    [_panel refresh];
}

- (void)toggleMiddleClick {
    Store.shared.middleClickEnabled = !Store.shared.middleClickEnabled;
    [Store.shared save];
    [self rebuildMenu];
}

- (void)toggleDoubleTapOption {
    Store.shared.doubleTapOptionEnabled = !Store.shared.doubleTapOptionEnabled;
    [Store.shared save];
    [self rebuildMenu];
}

- (void)toggleRequiresOption {
    Store.shared.requiresOption = !Store.shared.requiresOption;
    [Store.shared save];
    [self rebuildMenu];
}

- (void)openAccessibility {
    [MouseTap requestPermission];
}

- (void)revealStore {
    [Store.shared revealStoreFile];
}

- (void)quit {
    [NSApp terminate:nil];
}

@end


#pragma mark - Self Test（期 0 安全网，只走临时目录，不碰真实 store.json）

static int HGStoreSelfTest(void) {
    @autoreleasepool {
        NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
                         [NSString stringWithFormat:@"holdergent-selftest-%d", getpid()]];
        NSFileManager *fm = [NSFileManager defaultManager];
        [fm removeItemAtPath:dir error:NULL];
        [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
        NSString *storeFile = [dir stringByAppendingPathComponent:@"store.json"];

        int failures = 0;
#define HG_CHECK(cond, label) do { \
    if (!(cond)) { printf("\u2717 %s\n", label); failures++; } \
    else { printf("\u2713 %s\n", label); } \
} while (0)

        Store *st = [[Store alloc] initWithStorePath:storeFile];
        NSUInteger defaultCount = [[Store defaultWorkspaces] count];
        HG_CHECK(st.workspaces.count == defaultCount, "全新 store 载入默认分类");
        HG_CHECK(st.currentIndex == 0, "currentIndex 从 0 开始");
        HG_CHECK(st.hotKeyCode == (UInt32)kVK_DownArrow, "默认快捷键 keyCode");
        HG_CHECK(st.preferredWidth == 0 && st.preferredHeight == 0, "默认尺寸 0（自适应）");
        HG_CHECK(st.leftHandleEnabled && st.doubleTapOptionEnabled, "默认开关保持开启");

        NSInteger newIdx = [st addWorkspaceNamed:@"自检分类"];
        HG_CHECK(newIdx == (NSInteger)st.workspaces.count - 1, "新建分类追加到末尾");
        HG_CHECK([st.workspaces[newIdx][@"name"] isEqualToString:@"自检分类"], "新分类名字正确");
        HG_CHECK([st renameWorkspaceAtIndex:newIdx toName:@"改名分类"], "重命名返回 YES");
        HG_CHECK([st.workspaces[newIdx][@"name"] isEqualToString:@"改名分类"], "重命名生效");
        HG_CHECK(![st renameWorkspaceAtIndex:newIdx toName:@""], "空名字被拒绝");
        HG_CHECK(![st removeWorkspaceAtIndex:1000], "越界删除返回 NO");

        NSString *f1 = [dir stringByAppendingPathComponent:@"a.txt"];
        NSString *f2 = [dir stringByAppendingPathComponent:@"b.txt"];
        [@"a" writeToFile:f1 atomically:YES encoding:NSUTF8StringEncoding error:NULL];
        [@"b" writeToFile:f2 atomically:YES encoding:NSUTF8StringEncoding error:NULL];
        [st addURLs:@[[NSURL fileURLWithPath:f1], [NSURL fileURLWithPath:f2]]];
        HG_CHECK(st.currentItems.count == 2, "拖入两个文件后条目为 2");
        HG_CHECK(st.currentItems.firstObject[@"id"] != nil, "条目带 id");

        NSString *victim = st.currentItems.firstObject[@"id"];
        [st removeItemWithID:victim];
        HG_CHECK(st.currentItems.count == 1, "移除一条后剩 1");

        [st clearCurrent];
        HG_CHECK(st.currentItems.count == 0, "清空后为 0");

        [st save];
        HG_CHECK([fm fileExistsAtPath:storeFile], "save 写出 store.json");

        Store *reloaded = [[Store alloc] initWithStorePath:storeFile];
        HG_CHECK(reloaded.workspaces.count == st.workspaces.count, "重新载入分类数量一致");
        HG_CHECK([reloaded.workspaces[newIdx][@"name"] isEqualToString:@"改名分类"], "重新载入保留分类名");

        [fm removeItemAtPath:dir error:NULL];
        printf("== %s：%d 项失败 ==\n", failures == 0 ? "通过" : "失败", failures);
        return failures == 0 ? 0 : 1;
    }
}


#pragma mark - 角标金标渲染（期 0，离屏只读）

@interface HUBSheetCanvas : NSView
@end
@implementation HUBSheetCanvas
- (BOOL)isFlipped { return YES; }
- (void)drawRect:(NSRect)dirtyRect {
    [[NSColor colorWithSRGBRed:0.13 green:0.13 blue:0.145 alpha:1.0] setFill];
    NSRectFill(self.bounds);
}
@end

static NSBitmapImageRep *HUBRepFromView(NSView *view, NSSize size) {
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc]
        initWithBitmapDataPlanes:NULL pixelsWide:(NSInteger)size.width
                      pixelsHigh:(NSInteger)size.height bitsPerSample:8
                   samplesPerPixel:4 hasAlpha:YES isPlanar:NO
                  colorSpaceName:NSCalibratedRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    [view setFrame:NSMakeRect(0, 0, size.width, size.height)];
    [view cacheDisplayInRect:view.bounds toBitmapImageRep:rep];
    return rep;
}

static double HUBInkRatioAbove(NSBitmapImageRep *rep, int minAlpha) {
    if (!rep) return 0.0;
    NSInteger w = rep.pixelsWide, h = rep.pixelsHigh;
    unsigned char *px = rep.bitmapData;
    NSInteger bpr = rep.bytesPerRow;
    long inked = 0, total = (long)w * h;
    for (NSInteger y = 0; y < h; y++) {
        unsigned char *row = px + y * bpr;
        for (NSInteger x = 0; x < w; x++) {
            if (row[x * 4 + 3] > minAlpha) inked++;
        }
    }
    return total ? (double)inked / (double)total : 0.0;
}

static NSString *HUBSignature(NSBitmapImageRep *rep) {
    if (!rep) return @"nil";
    NSInteger w = rep.pixelsWide, h = rep.pixelsHigh;
    unsigned char *px = rep.bitmapData;
    NSInteger bpr = rep.bytesPerRow;
    uint64_t hash = 1469598103934665603ULL;
    for (NSInteger y = 0; y < h; y++) {
        unsigned char *row = px + y * bpr;
        for (NSInteger x = 0; x < w * 4; x++) {
            hash ^= row[x];
            hash *= 1099511628211ULL;
        }
    }
    return [NSString stringWithFormat:@"%016llx", (unsigned long long)hash];
}

static LeftHandleView *HUBMakeHandle(CGFloat scale, BOOL hovered) {
    HubHandleMetrics m = HubHandleMetricsForScale(scale);
    LeftHandleView *v = [[LeftHandleView alloc] initWithFrame:NSMakeRect(0, 0, m.box, m.box)];
    v.handleScale = scale;
    v.isOpenProvider = ^BOOL { return NO; };
    if (hovered) [v setHoveredForTest:YES];
    return v;
}

static int HUBRenderHandleSheet(NSString *path) {
    @autoreleasepool {
        int failures = 0;
#define HUB_CHECK(cond, label) do { \
    if (!(cond)) { printf("\u2717 %s\n", label); failures++; } \
    else { printf("\u2713 %s\n", label); } \
} while (0)

        HubHandleMetrics m10 = HubHandleMetricsForScale(1.0);
        HubHandleMetrics m16 = HubHandleMetricsForScale(1.6);
        HubHandleMetrics m07 = HubHandleMetricsForScale(0.7);
        HUB_CHECK(m10.thickness >= 5.0 && m10.arm >= 56.0, "1.0 档臂粗/臂长下限");
        HUB_CHECK(m16.box > m10.box, "1.6 档比 1.0 档更大");
        HUB_CHECK(m07.box < m10.box, "0.7 档比 1.0 档更小");
        HUB_CHECK(m07.thickness >= 5.0 && m07.thickness <= m10.thickness, "0.7 档臂粗不小于下限且不大于 1.0 档");

        LeftHandleView *normal = HUBMakeHandle(1.0, NO);
        LeftHandleView *hover = HUBMakeHandle(1.0, YES);
        LeftHandleView *big = HUBMakeHandle(1.6, YES);

        NSBitmapImageRep *rn = HUBRepFromView(normal, NSMakeSize(m10.box, m10.box));
        NSBitmapImageRep *rh = HUBRepFromView(hover, NSMakeSize(m10.box, m10.box));
        NSBitmapImageRep *rb = HUBRepFromView(big, NSMakeSize(m16.box, m16.box));

        HUB_CHECK(HUBInkRatioAbove(rn, 20) > 0.01, "1.0 常态角标有绘制");
        HUB_CHECK(![HUBSignature(rn) isEqualToString:HUBSignature(rh)], "悬停态与常态不同");
        HUB_CHECK(![HUBSignature(rn) isEqualToString:HUBSignature(rb)], "1.6 档与 1.0 档不同");

        if (path.length > 0) {
            CGFloat W = 540, H = 220;
            NSView *canvas = [[HUBSheetCanvas alloc] initWithFrame:NSMakeRect(0, 0, W, H)];
            CGFloat x = 20;
            for (LeftHandleView *v in @[normal, hover, big]) {
                NSRect f = v.frame;
                f.origin = NSMakePoint(x, H - NSHeight(f) - 20);
                v.frame = f;
                [canvas addSubview:v];
                x += NSWidth(f) + 30;
            }
            NSBitmapImageRep *rc = HUBRepFromView(canvas, NSMakeSize(W, H));
            NSData *png = [rc representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
            HUB_CHECK([png writeToFile:path atomically:YES], "角标金标写盘成功");
        }

        printf("== %s：%d 项失败 ==\n", failures == 0 ? "通过" : "失败", failures);
        return failures == 0 ? 0 : 1;
    }
}

#pragma mark - Main

int main(int argc, const char *argv[]) {
    if (argc > 1 && strcmp(argv[1], "--selftest") == 0) {
        int failures = HGStoreSelfTest();
        if (argc > 2) {
            NSString *path = [NSString stringWithUTF8String:argv[2]];
            failures += HUBRenderHandleSheet(path);
        }
        return failures == 0 ? 0 : 1;
    }
    if (argc > 1 && strcmp(argv[1], "--render-handle") == 0) {
        NSString *path = (argc > 2) ? [NSString stringWithUTF8String:argv[2]] : nil;
        return HUBRenderHandleSheet(path);
    }
    @autoreleasepool {
        NSString *lockPath = [NSTemporaryDirectory() stringByAppendingPathComponent:@"com.wilkins.holdergent.lock"];
        int lockFD = open(lockPath.fileSystemRepresentation, O_CREAT | O_RDWR, 0644);
        if (lockFD >= 0 && flock(lockFD, LOCK_EX | LOCK_NB) != 0) {
            NSLog(@"HolderGent 已在运行，本次启动退出");
            return 0;
        }

        NSApplication *app = [NSApplication sharedApplication];
        AppDelegate *delegate = [[AppDelegate alloc] init];
        app.delegate = delegate;
        [app setActivationPolicy:NSApplicationActivationPolicyAccessory];
        [app run];
    }
    return 0;
}
