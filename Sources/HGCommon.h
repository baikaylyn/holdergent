#pragma once

#import <Cocoa/Cocoa.h>
#import <Carbon/Carbon.h>
#import <QuartzCore/QuartzCore.h>
#import <ApplicationServices/ApplicationServices.h>

// 面板尺寸
extern const CGFloat kPanelWidth;
extern const CGFloat kMinPanelWidth;
extern const CGFloat kPanelHeight;
extern const CGFloat kPanelRadius;
extern const CGFloat kItemWidth;
extern const CGFloat kItemHeight;
extern const CGFloat kGridPadding;
extern const CGFloat kGridSpacing;
extern const CGFloat kPathBarHeight;
extern const CGFloat kPathBarGap;

/// 横版上限：宽度吃满屏幕（留 120pt 边距），但不无限拉宽，超过就让它折行
CGFloat HubMaxPanelWidth(void);

// 配色
NSColor *HubPageColor(void);
CGFloat HubGlassTintAlpha(void);
NSColor *HubCardColor(void);
NSColor *HubCardColorHover(void);
NSColor *HubCardStroke(void);
NSColor *HubItemCardColor(void);
NSColor *HubItemCardStroke(void);
NSColor *HubItemHoverColor(void);
NSColor *HubItemSelectedFill(void);
NSColor *HubTextPrimary(void);
NSColor *HubTextSecondary(void);
NSColor *HubAccentTeal(void);
NSColor *HubAccentWarm(void);

/// 圆角遮罩：让毛玻璃本体按圆角裁切
NSImage *HubRoundedMask(CGFloat radius);

extern NSString *const kHubDebugLog;
/// 仅在 /tmp/holdergent-debug 存在时落盘
void HubLog(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);

/// 图标缩放（滑轨 0.65…1.6）。所有网格尺寸都从这里取，改滑轨即刻重排。
CGFloat HubIconScale(void);
CGFloat HubItemWidth(void);
CGFloat HubItemHeight(void);
CGFloat HubIconSide(void);

/// 能不能「进到里面看」：.app / .bundle 的 isDirectory 也是 YES，但双击应当是打开而不是浏览
BOOL HubPathIsBrowsableDirectory(NSString *path);
/// 目标已存在时退让为「名字 2」「名字 3」…，避免拖入同名文件直接覆盖
NSString *HubAvailableDestination(NSString *directory, NSString *filename);
/// 路径条显示：~/ 缩写
NSString *HubDisplayPath(NSString *path);
/// 字节数格式化为 KB/MB/GB（bytes ≤ 0 返回空串）
NSString *HubFormatByteCount(long long bytes);

// 快捷键显示
BOOL HubKeyIsFunctionKey(UInt32 keyCode);
NSString *HubKeyName(UInt32 keyCode, NSString *characters);
NSString *HubHotKeyDisplayWithName(NSString *name, UInt32 modifiers);
NSString *HubHotKeyDisplayString(UInt32 keyCode, UInt32 modifiers);

// 左侧把手度量
typedef struct {
    CGFloat thickness;   // 臂粗
    CGFloat arm;         // 臂长（角 → 末端中心）
    CGFloat box;         // 展示窗口边长
    CGFloat zoneThick;  // 窄热条宽度（竖条宽 / 横条高），比描边略宽便于点中
} HubHandleMetrics;

/// 角标尺寸的唯一口径：绘制与窗口大小都从这里取，只调 scale 就整体缩放
HubHandleMetrics HubHandleMetricsForScale(CGFloat scale);

// 左侧抽屉把手（贴屏幕左缘中部的竖向药丸，独立于左下角 L）
typedef struct {
    CGFloat pillWidth;     // 药丸宽
    CGFloat pillHeight;    // 药丸高
    CGFloat windowWidth;   // 窗口宽（含左右余量，也是命中宽度）
    CGFloat windowHeight;  // 窗口高（含上下余量，也是命中高度）
} HubSideHandleMetrics;

/// 左侧抽屉把手的唯一口径：窗口 frame 与药丸绘制都从这里取
HubSideHandleMetrics HubSideHandleMetricsMake(void);

/// 面板对格子的回调面（HubItemView / HubGridView 与 HubPanelController 之间的约定）
@protocol HubPanelActions <NSObject>
- (void)hidePanel;
- (void)refreshContent;
/// 双击：文件夹进面板内浏览，其它交给系统默认程序
- (void)openItem:(NSDictionary *)item;
/// 拖拽悬停在文件夹上（spring-load）
- (void)springLoadPath:(NSString *)path;
- (void)cancelSpringLoad;
/// 当前分类是否支持条目内部拖拽排序（引用型分类、非浏览态）
- (BOOL)canReorderCurrentWorkspace;
/// 窗口坐标命中网格返回条目视图，未命中返回 nil
- (id)itemViewAtWindowPoint:(NSPoint)windowPoint;
/// 网格内拖拽：把源条目重排到目标条目之前
- (void)reorderItemView:(id)sourceView toItemView:(id)targetView;
/// 切换置顶（仅引用型条目）
- (void)togglePinItem:(NSDictionary *)item;
/// 把文件本体写入剪贴板（可在访达 ⌘V 粘贴）
- (void)copyFileToPasteboard:(NSDictionary *)item;
/// 隐藏条目（仅引用型条目，可在管理菜单恢复）
- (void)hideItem:(NSDictionary *)item;
/// 鼠标单击选中某条目（按条目 ID 定位下标，供详情条与选中描边同步）
- (void)selectItemWithID:(NSString *)identifier;
/// 为条目绑定全局热键（弹出录制面板，上下文转给 AppDelegate）
- (void)bindHotKeyForItem:(NSDictionary *)item;
/// 清除条目已绑的全局热键
- (void)clearHotKeyForItem:(NSDictionary *)item;
/// 用系统 QuickLook 面板预览该条目
- (void)previewItem:(NSDictionary *)item;
@end
