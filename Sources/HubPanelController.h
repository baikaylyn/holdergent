#pragma once

#import "HGCommon.h"
@import QuickLookUI;

@interface HubPanelController : NSObject <HubPanelActions, QLPreviewPanelDataSource, QLPreviewPanelDelegate>
@property (nonatomic, assign, readonly) BOOL isVisible;
@property (nonatomic, copy) void (^onAddRequest)(void);
@property (nonatomic, copy) void (^onWorkspaceChange)(NSInteger index);
/// 条目绑定全局热键：AppDelegate 用它弹出录制面板
@property (nonatomic, copy) void (^onBindHotKey)(NSDictionary *item);
/// 条目热键被清除：AppDelegate 用它注销对应全局热键
@property (nonatomic, copy) void (^onHotKeyBindingChanged)(NSString *itemID);
/// 内容刷新后：AppDelegate 用它按 Store 重算条目热键注册
@property (nonatomic, copy) void (^onContentReloaded)(void);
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
/// 左抽屉：拖出进度 / 是否已停靠 / 展开 / 收回（AppDelegate 的把手回调会用）
- (void)setLeftPullProgress:(CGFloat)progress;
@property (nonatomic, assign, readonly) BOOL isLeftDocked;
- (void)presentLeftDrawer;
- (void)retractLeftDrawer;
@end

