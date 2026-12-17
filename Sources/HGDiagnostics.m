// 由 Sources/HolderGent.m 拆出（期 2，2026-11-25）。逻辑逐行搬运，仅换文件。

#import "HGDiagnostics.h"
#import "HGCommon.h"
#import "Store.h"
#import "LeftHandleView.h"
#import "LeftPillView.h"
#import "HubContextMenu.h"
#import "HGUpdate.h"


#pragma mark - Self Test（期 0 安全网，只走临时目录，不碰真实 store.json）

int HGStoreSelfTest(void) {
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
        HG_CHECK(st.leftHandleEnabled && st.cornerHandleEnabled && st.doubleTapOptionEnabled, "默认开关保持开启（左侧把手 + 左下角 L + 双击 ⌥）");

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

        // 重复条目：手动写入两条同路径，应只检出并清理后写入的那条
        [st addURLs:@[[NSURL fileURLWithPath:f1]]];
        NSMutableArray *items = st.currentWorkspace[@"items"];
        [items addObject:@{ @"id": [[NSUUID UUID] UUIDString], @"path": f1, @"addedAt": @0 }];
        HG_CHECK(st.currentItems.count == 2, "手动写入重复条目为 2");
        HG_CHECK([st duplicateItemIDsInCurrent].count == 1, "检出 1 条重复");
        NSInteger dupRemoved = [st removeDuplicateItemsInCurrent];
        HG_CHECK(dupRemoved == 1 && st.currentItems.count == 1, "清理重复后剩 1");

        // 条目热键绑定 / 读取 / 持久化 / 清除
        NSString *hkItemID = st.currentItems.firstObject[@"id"];
        UInt32 hkCode = kVK_ANSI_1;
        UInt32 hkMods = cmdKey | optionKey;
        [st setItemHotKeyCode:hkCode modifiers:hkMods itemID:hkItemID];
        HG_CHECK([st hotKeyCodeForItemID:hkItemID] == hkCode, "条目热键 keyCode 写入读取一致");
        HG_CHECK([st hotKeyModifiersForItemID:hkItemID] == hkMods, "条目热键 modifiers 写入读取一致");
        HG_CHECK([st allHotKeyBoundItems].count == 1, "枚举到 1 条已绑热键");
        [st save];
        Store *hkReload = [[Store alloc] initWithStorePath:storeFile];
        HG_CHECK([hkReload hotKeyCodeForItemID:hkItemID] == hkCode, "重新载入保留条目热键");
        [st clearItemHotKey:hkItemID];
        HG_CHECK([st hotKeyCodeForItemID:hkItemID] == 0, "清除后 keyCode 为 0");
        HG_CHECK([st allHotKeyBoundItems].count == 0, "清除后枚举为空");

        // 最近使用记录：引用条目写 lastOpened 并按路径记 recentOpens；目录型（id=路径）同样落盘
        NSString *recentPath = st.currentItems.firstObject[@"path"];
        NSString *recentID = st.currentItems.firstObject[@"id"];
        [st markItemOpened:recentID];
        HG_CHECK([st.currentItems.firstObject[@"lastOpened"] doubleValue] > 0, "引用条目 lastOpened 写入");
        HG_CHECK([st recentOpenedTimeForPath:recentPath] > 0, "引用条目按路径记入 recentOpens");
        NSString *dirLikePath = [dir stringByAppendingPathComponent:@"App.app"];
        [st markItemOpened:dirLikePath];
        HG_CHECK([st recentOpenedTimeForPath:dirLikePath] > 0, "目录型条目按路径记录最近打开");
        [st save];
        Store *recentReload = [[Store alloc] initWithStorePath:storeFile];
        HG_CHECK([recentReload recentOpenedTimeForPath:recentPath] > 0, "重载保留引用条目最近打开");
        HG_CHECK([recentReload recentOpenedTimeForPath:dirLikePath] > 0, "重载保留目录型最近打开");

        // 备份导出 / 导入到另一个临时 store
        NSString *backup = [dir stringByAppendingPathComponent:@"backup.json"];
        NSError *backupErr = nil;
        HG_CHECK([st exportStoreToURL:[NSURL fileURLWithPath:backup] error:&backupErr], "导出备份成功");
        Store *restored = [[Store alloc] initWithStorePath:[dir stringByAppendingPathComponent:@"restore.json"]];
        HG_CHECK([restored importStoreFromURL:[NSURL fileURLWithPath:backup] error:&backupErr], "从备份导入成功");
        HG_CHECK(restored.currentItems.count == st.currentItems.count, "导入后条目数一致");

        [st save];
        HG_CHECK([fm fileExistsAtPath:storeFile], "save 写出 store.json");

        Store *reloaded = [[Store alloc] initWithStorePath:storeFile];
        HG_CHECK(reloaded.workspaces.count == st.workspaces.count, "重新载入分类数量一致");
        HG_CHECK([reloaded.workspaces[newIdx][@"name"] isEqualToString:@"改名分类"], "重新载入保留分类名");

        // 左侧把手与左下角 L 形角标相互独立：关一侧不影响另一侧
        st.leftHandleEnabled = NO;
        [st save];
        Store *sepA = [[Store alloc] initWithStorePath:storeFile];
        HG_CHECK(!sepA.leftHandleEnabled && sepA.cornerHandleEnabled, "关左侧把手不影响左下角 L");
        st.leftHandleEnabled = YES;
        st.cornerHandleEnabled = NO;
        [st save];
        Store *sepB = [[Store alloc] initWithStorePath:storeFile];
        HG_CHECK(sepB.leftHandleEnabled && !sepB.cornerHandleEnabled, "关左下角 L 不影响左侧把手");
        st.cornerHandleEnabled = YES;
        [st save];

        // 旧 store 没有 cornerHandleEnabled 字段时，默认开启左下角 L
        NSString *legacyFile = [dir stringByAppendingPathComponent:@"legacy.json"];
        NSDictionary *legacy = @{ @"workspaces": @[@{ @"name": @"旧分类", @"items": @[] }],
                                  @"currentIndex": @0,
                                  @"leftHandleEnabled": @NO };
        [[NSJSONSerialization dataWithJSONObject:legacy options:0 error:NULL] writeToFile:legacyFile atomically:YES];
        Store *legacyStore = [[Store alloc] initWithStorePath:legacyFile];
        HG_CHECK(!legacyStore.leftHandleEnabled && legacyStore.cornerHandleEnabled, "旧 store 缺 cornerHandleEnabled 时默认开启左下角 L");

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

int HUBRenderHandleSheet(NSString *path) {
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

        // 热区几何：窄条尺寸来自公共度量，比描边略宽便于点中
        HUB_CHECK(m10.zoneThick == m10.thickness + 8.0, "热条厚度 = 臂粗 + 8pt");
        HUB_CHECK(m10.zoneThick > m10.thickness, "热条比描边宽便于点中");
        HUB_CHECK(m10.arm >= m10.zoneThick, "臂长不短于热条厚度");

        // 段绘制隔离：竖 / 横热区视图透明不绘制，墨量应接近 0
        LeftHandleView *vZone = [[LeftHandleView alloc] initWithFrame:NSMakeRect(0, 0, m10.zoneThick, m10.arm)];
        vZone.handleScale = 1.0;
        vZone.zoneSegment = 1;
        NSBitmapImageRep *rvz = HUBRepFromView(vZone, NSMakeSize(m10.zoneThick, m10.arm));
        HUB_CHECK(HUBInkRatioAbove(rvz, 20) < 0.01, "竖直热区视图透明不绘制");

        LeftHandleView *hZone = [[LeftHandleView alloc] initWithFrame:NSMakeRect(0, 0, m10.arm, m10.zoneThick)];
        hZone.handleScale = 1.0;
        hZone.zoneSegment = 2;
        NSBitmapImageRep *rhz = HUBRepFromView(hZone, NSMakeSize(m10.arm, m10.zoneThick));
        HUB_CHECK(HUBInkRatioAbove(rhz, 20) < 0.01, "水平热区视图透明不绘制");

        // 左侧抽屉把手（独立药丸）：窗口只比药丸大一圈，绘制与悬停态都正常
        HubSideHandleMetrics sm = HubSideHandleMetricsMake();
        HUB_CHECK(sm.pillWidth >= 4.0 && sm.pillHeight >= 60.0, "左侧把手药丸尺寸下限");
        HUB_CHECK(sm.windowWidth > sm.pillWidth && sm.windowHeight > sm.pillHeight, "左侧把手窗口比药丸大一圈命中余量");
        LeftPillView *pill = [[LeftPillView alloc] initWithFrame:NSMakeRect(0, 0, sm.windowWidth, sm.windowHeight)];
        NSBitmapImageRep *rp = HUBRepFromView(pill, NSMakeSize(sm.windowWidth, sm.windowHeight));
        HUB_CHECK(HUBInkRatioAbove(rp, 20) > 0.05, "左侧把手常态有绘制");
        LeftPillView *pillHover = [[LeftPillView alloc] initWithFrame:NSMakeRect(0, 0, sm.windowWidth, sm.windowHeight)];
        [pillHover setHoveredForTest:YES];
        NSBitmapImageRep *rph = HUBRepFromView(pillHover, NSMakeSize(sm.windowWidth, sm.windowHeight));
        HUB_CHECK(![HUBSignature(rp) isEqualToString:HUBSignature(rph)], "左侧把手悬停态与常态不同");

        // 自绘右键菜单：菜单项属性、行悬停/危险/禁用态、实心圆角卡片、尺寸计算
        HubContextMenuItem *cmNormal = [HubContextMenuItem itemWithTitle:@"在访达中显示"
                                                                  symbol:@"folder"
                                                                 handler:^{}];
        HubContextMenuItem *cmDanger = [HubContextMenuItem itemWithTitle:@"移到废纸篓"
                                                                  symbol:@"trash"
                                                                  detail:nil
                                                             destructive:YES
                                                                 handler:^{}];
        HubContextMenuItem *cmDisabled = [HubContextMenuItem disabledItemWithTitle:@"正在处理…"
                                                                           symbol:@"hourglass"];
        HubContextMenuItem *cmHotKey = [HubContextMenuItem itemWithTitle:@"修改快捷键"
                                                                  symbol:@"keyboard"
                                                                  detail:@"⌥⌘↓"
                                                             destructive:NO
                                                                 handler:^{}];
        HUB_CHECK(cmNormal.isEnabled && !cmNormal.isDestructive && !cmNormal.isSeparator, "菜单项：普通项可用非危险");
        HUB_CHECK(cmDanger.isDestructive && !cmDisabled.isEnabled, "菜单项：危险项与禁用项标记正确");
        HUB_CHECK([HubContextMenuItem separatorItem].isSeparator, "菜单项：分隔项识别");
        HUB_CHECK([cmHotKey.detail isEqualToString:@"⌥⌘↓"], "菜单项：右侧快捷键小字保留");


        HubContextMenuRowView *cmRowN = [[HubContextMenuRowView alloc] initWithItem:cmNormal];
        HubContextMenuRowView *cmRowH = [[HubContextMenuRowView alloc] initWithItem:cmNormal];
        [cmRowH setHoveredForTest:YES];
        NSBitmapImageRep *rcmN = HUBRepFromView(cmRowN, NSMakeSize(260, 32));
        NSBitmapImageRep *rcmH = HUBRepFromView(cmRowH, NSMakeSize(260, 32));
        HUB_CHECK(HUBInkRatioAbove(rcmN, 20) > 0.01, "菜单行常态有绘制");
        HUB_CHECK(![HUBSignature(rcmN) isEqualToString:HUBSignature(rcmH)], "菜单行悬停态与常态不同");
        HubContextMenuItem *cmSub = [HubContextMenuItem submenuItemWithTitle:@"工作空间"
                                                                       symbol:@"square.grid.2x2"
                                                                     children:@[cmNormal]];
        HUB_CHECK(cmSub.submenu.count == 1 && cmSub.handler == nil, "菜单项：分组子菜单项");
        HubContextMenuItem *cmChecked = [HubContextMenuItem checkItemWithTitle:@"角标大小"
                                                                         symbol:@"folder"
                                                                        checked:YES
                                                                        handler:^{}];
        HUB_CHECK(cmChecked.showsCheck && cmChecked.isChecked, "菜单项：勾选项标记");
        HubContextMenuRowView *cmRowSub = [[HubContextMenuRowView alloc] initWithItem:cmSub];
        [cmRowSub setHoveredForTest:YES];
        NSBitmapImageRep *rcmSub = HUBRepFromView(cmRowSub, NSMakeSize(260, 32));
        HUB_CHECK(![HUBSignature(rcmSub) isEqualToString:HUBSignature(rcmH)], "分组行带右箭头与普通行不同");
        HubContextMenuRowView *cmRowChk = [[HubContextMenuRowView alloc] initWithItem:cmChecked];
        NSBitmapImageRep *rcmChk = HUBRepFromView(cmRowChk, NSMakeSize(260, 32));
        HubContextMenuItem *cmUnchecked = [HubContextMenuItem checkItemWithTitle:@"角标大小"
                                                                           symbol:@"folder"
                                                                          checked:NO
                                                                          handler:^{}];
        NSBitmapImageRep *rcmUnchk = HUBRepFromView([[HubContextMenuRowView alloc] initWithItem:cmUnchecked], NSMakeSize(260, 32));
        HUB_CHECK(![HUBSignature(rcmChk) isEqualToString:HUBSignature(rcmUnchk)], "勾选/未勾选行观感不同");

        HubContextMenuRowView *cmRowD = [[HubContextMenuRowView alloc] initWithItem:cmDanger];
        [cmRowD setHoveredForTest:YES];
        NSBitmapImageRep *rcmD = HUBRepFromView(cmRowD, NSMakeSize(260, 32));
        HUB_CHECK(![HUBSignature(rcmD) isEqualToString:HUBSignature(rcmH)], "危险项悬停用暖色区分");

        HubContextMenuRowView *cmRowOff = [[HubContextMenuRowView alloc] initWithItem:cmDisabled];
        NSBitmapImageRep *rcmOff = HUBRepFromView(cmRowOff, NSMakeSize(260, 32));
        HUB_CHECK(![HUBSignature(rcmOff) isEqualToString:HUBSignature(rcmN)], "禁用项与可用项观感不同");

        HubContextMenuItem *cmLong = [HubContextMenuItem itemWithTitle:@"这是一个非常非常非常非常非常非常非常非常长的菜单项标题用来验证宽度上限"
                                                               symbol:@"folder"
                                                              handler:^{}];
        NSSize cmSize2 = [HubContextMenu sizeForItems:@[cmNormal, cmHotKey]
                                               header:@"Safari"
                                               detail:@"/Applications/Safari.app"];
        NSSize cmSize5 = [HubContextMenu sizeForItems:@[cmNormal, cmHotKey, cmNormal, cmDanger, cmNormal]
                                               header:@"Safari"
                                               detail:@"/Applications/Safari.app"];
        HUB_CHECK(cmSize5.height > cmSize2.height, "菜单高度随条目数增加");
        HUB_CHECK(cmSize2.width >= 236.0 && cmSize2.width <= 360.0, "菜单宽度落在 236–360 区间");
        NSSize cmSizeLong = [HubContextMenu sizeForItems:@[cmLong] header:nil detail:nil];
        HUB_CHECK(cmSizeLong.width <= 360.0, "超长标题宽度夹到上限");

        HubContextMenuPanelView *cmCard = [[HubContextMenuPanelView alloc] initWithFrame:NSMakeRect(0, 0, 260, 180)];
        NSBitmapImageRep *rcmCard = HUBRepFromView(cmCard, NSMakeSize(260, 180));
        HUB_CHECK(HUBInkRatioAbove(rcmCard, 250) > 0.5, "菜单卡片主体实心深色");
        unsigned char *cmPx = rcmCard.bitmapData;
        if (cmPx) {
            NSInteger cmBpr = rcmCard.bytesPerRow;
            unsigned char cornerA = cmPx[3];
            unsigned char centerA = cmPx[(90 * cmBpr) + (130 * 4) + 3];
            HUB_CHECK(cornerA < 40 && centerA > 240, "菜单卡片圆角外透明、内部不透明");
        } else {
            HUB_CHECK(NO, "菜单卡片圆角外透明、内部不透明");
        }

        HubContextMenuHeaderView *cmHeader = [[HubContextMenuHeaderView alloc] initWithFrame:NSMakeRect(0, 0, 260, 42)];
        cmHeader.title = @"Safari";
        cmHeader.detail = @"/Applications/Safari.app";
        NSBitmapImageRep *rcmHeader = HUBRepFromView(cmHeader, NSMakeSize(260, 42));
        HUB_CHECK(HUBInkRatioAbove(rcmHeader, 20) > 0.01, "菜单头部标题与路径有绘制");

        // 强调色圆点（检查更新有新版本时）
        HubContextMenuItem *cmDotOn = [HubContextMenuItem itemWithTitle:@"检查更新" symbol:@"arrow.down.circle"
                                                                 detail:@"发现 v1.15.0" destructive:NO handler:^{}];
        cmDotOn.showsAccentDot = YES;
        HubContextMenuItem *cmDotOff = [HubContextMenuItem itemWithTitle:@"检查更新" symbol:@"arrow.down.circle"
                                                                  detail:@"发现 v1.15.0" destructive:NO handler:^{}];
        HubContextMenuRowView *cmRowDotOn = [[HubContextMenuRowView alloc] initWithItem:cmDotOn];
        HubContextMenuRowView *cmRowDotOff = [[HubContextMenuRowView alloc] initWithItem:cmDotOff];
        NSBitmapImageRep *rcmDotOn = HUBRepFromView(cmRowDotOn, NSMakeSize(260, 32));
        NSBitmapImageRep *rcmDotOff = HUBRepFromView(cmRowDotOff, NSMakeSize(260, 32));
        HUB_CHECK(![HUBSignature(rcmDotOn) isEqualToString:HUBSignature(rcmDotOff)], "有新版本圆点与普通行观感不同");

        HUB_CHECK([HGUpdate runSelfTest], "更新检查模块自检（版本比较 / 链接解析 / 文案不泄漏来源）");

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
