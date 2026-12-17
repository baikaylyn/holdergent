#pragma once

#import "HGCommon.h"

/// 条目排序方式
typedef NS_ENUM(NSInteger, HubSortMode) {
    HubSortManual = 0,   // 手动顺序（拖拽排序后的数组顺序）
    HubSortName   = 1,   // 名称
    HubSortDate   = 2,   // 添加 / 修改时间，新→旧
    HubSortType   = 3,   // 类型（文件夹优先，再按扩展名）
    HubSortSize   = 4,   // 大小，大→小
    HubSortRecent = 5,   // 最近使用（按打开时间，新→旧）
};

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
/// 左侧把手（贴屏幕左缘中部，拖出 / 点开抽屉）；与左下角 L 形角标相互独立
@property (nonatomic, assign) BOOL leftHandleEnabled;
/// 左下角 L 形角标（点击 / 触发角 / 拖出抽屉）；与左侧把手相互独立
@property (nonatomic, assign) BOOL cornerHandleEnabled;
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
/// 首次启动的默认分类（自检也用）
+ (NSMutableArray<NSMutableDictionary *> *)defaultWorkspaces;
- (NSMutableDictionary *)currentWorkspace;
- (NSArray<NSDictionary *> *)currentItems;
- (void)addURLs:(NSArray<NSURL *> *)urls;
- (void)addURLs:(NSArray<NSURL *> *)urls toIndex:(NSInteger)index;
- (void)addURLs:(NSArray<NSURL *> *)urls toIndex:(NSInteger)index silently:(BOOL)silently;
- (void)removeItemWithID:(NSString *)identifier;
- (void)removeItemWithID:(NSString *)identifier fromIndex:(NSInteger)index;
- (void)clearCurrent;
/// 当前分类排序方式（目录型分类同样适用排序展示）
@property (assign) HubSortMode sortMode;
/// YES = 列表视图，NO = 网格视图
@property (assign) BOOL listViewEnabled;
/// 最近打开记录：key=条目路径，value=打开时间戳；目录型分类条目不落持久条目，统一在此按路径记录
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSNumber *> *recentOpens;
/// 条目是否已置顶（仅引用型分类持久化）
- (BOOL)isItemPinnedWithID:(NSString *)identifier;
- (void)setItemPinned:(BOOL)pinned itemID:(NSString *)identifier;
/// 记录条目本次被打开（最近使用排序用）；目录型条目按路径记入 recentOpens
- (void)markItemOpened:(NSString *)identifier;
/// 按路径取最近打开时间戳；无记录返回 0
- (double)recentOpenedTimeForPath:(NSString *)path;
/// 条目是否被隐藏（仅引用型分类持久化）
- (BOOL)isItemHiddenWithID:(NSString *)identifier;
- (void)setItemHidden:(BOOL)hidden itemID:(NSString *)identifier;
/// 当前分类里被隐藏的条目（供恢复菜单列出）
- (NSArray<NSDictionary *> *)hiddenItemsInCurrent;
- (void)unhideItemWithID:(NSString *)identifier;
/// 引用型分类：把指定条目移动到目标条目之前（拖拽排序）
- (void)moveItemWithID:(NSString *)sourceID beforeItemID:(NSString *)targetID;
/// 条目绑定的全局热键（code/modifiers 为 0 表示未绑定；仅引用型分类持久化）
- (UInt32)hotKeyCodeForItemID:(NSString *)identifier;
- (UInt32)hotKeyModifiersForItemID:(NSString *)identifier;
/// 绑定 / 更新条目热键；code 或 modifiers 为 0 时清除绑定
- (void)setItemHotKeyCode:(UInt32)code modifiers:(UInt32)modifiers itemID:(NSString *)identifier;
- (void)clearItemHotKey:(NSString *)identifier;
/// 所有已绑热键条目（启动时重注册用）：@[@{@"id":.., @"code":.., @"modifiers":..}, ...]
- (NSArray<NSDictionary *> *)allHotKeyBoundItems;
/// 清理当前分类里源文件已不存在的悬空条目，返回清理条数
- (NSInteger)cleanMissingItems;
/// 当前分类里同路径重复条目的 ID（每组保留首个，其余为待清理）
- (NSArray<NSString *> *)duplicateItemIDsInCurrent;
/// 清理当前分类重复条目，返回清理条数
- (NSInteger)removeDuplicateItemsInCurrent;
/// 导出配置到指定文件 URL；写入失败返回 NO
- (BOOL)exportStoreToURL:(NSURL *)url error:(NSError **)error;
/// 从指定备份文件导入配置（校验结构后覆盖），失败返回 NO 并填 error
- (BOOL)importStoreFromURL:(NSURL *)url error:(NSError **)error;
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

