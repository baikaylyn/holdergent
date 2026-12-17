#pragma once

// 控制器内部：ivar 与跨文件私有方法。拆成多个分类后，ivar 只在这里声明一次。
#import "HubPanelController.h"
#import "HGCommon.h"
#import "Store.h"
#import "WheelPanel.h"
#import "DropEffectView.h"
#import "HubItemView.h"
#import "HubGridView.h"
#import "HubTabButton.h"
#import "HubTabBar.h"
#import "HubContextMenu.h"

@interface HubPanelController () {
    WheelPanel *_panel;
    DropEffectView *_background;
    NSScrollView *_scroll;
    HubGridView *_grid;
    HubTabBar *_tabStack;
    NSButton *_addButton;
    NSButton *_sortButton;
    NSButton *_viewToggleButton;
    NSTextField *_emptyLabel;
    NSView *_divider;
    NSStackView *_header;
    CAGradientLayer *_tintLayer;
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

    // 运行态指示点轮询（面板可见时低频刷新，不重建网格）
    NSTimer *_runningTimer;

    // 面板内搜索过滤
    NSSearchField *_searchField;
    NSString *_searchText;

    // 键盘导航选中项下标（-1 表示无选中）
    NSInteger _selectedIndex;

    // 底部选中条目元信息详情条
    NSView *_detailBar;
    NSTextField *_detailLabel;

    // QuickLook 预览：当前可预览条目 URL 列表与起点下标
    NSArray<NSURL *> *_previewURLs;
}
- (instancetype)init;
- (NSWindow *)panelWindow;
- (BOOL)isVisible;
- (void)refresh;
- (void)reloadContentSync;
- (void)transitionToNewContent;
- (void)animateToContentSize;
- (void)finishContentTransition;
- (NSRect)centeredFrameForSize:(NSSize)size;
- (void)rebuildTabs;
- (NSArray<HubContextMenuItem *> *)tabContextMenuItemsForIndex:(NSInteger)index;
- (void)revealWorkspaceFolderFromMenu:(NSInteger)index;
- (void)refreshContent;
- (void)forceRefreshContent;
- (void)scrollBoundsChanged:(NSNotification *)notification;
- (BOOL)isBrowsing;
- (NSString *)browsePath;
- (void)commitManualFrame;
- (void)exitBrowseToWorkspace;
- (void)goUpOneLevel;
- (void)hide;
- (void)hideIfVisible;
- (void)newFolderWorkspaceAction:(id)sender;
- (void)newWorkspaceTapped:(id)sender;
- (void)pinToScreen:(NSScreen *)screen;
- (void)presentLeftDrawer;
- (void)resetLeftAnchorForScreenChange;
- (void)retractLeftDrawer;
- (void)setLeftPullProgress:(CGFloat)progress;
- (void)show;
- (void)showFromBottomLeftCorner:(NSScreen *)screen;
- (void)stripLayerAnimations:(CALayer *)layer;
- (void)hidePanel;
- (void)openItem:(NSDictionary *)item;
- (void)selectItemWithID:(NSString *)identifier;
- (void)bindHotKeyForItem:(NSDictionary *)item;
- (void)clearHotKeyForItem:(NSDictionary *)item;
- (void)previewItem:(NSDictionary *)item;
- (void)springLoadPath:(NSString *)path;
- (void)cancelSpringLoad;
@end

@interface HubPanelController (Layout)
- (NSSize)targetSizeForCurrentContent;
- (void)updatePanelSize;
- (void)layoutForCurrentSize;
- (NSScreen *)screenForPanel;
@end

@interface HubPanelController (Presentation)
- (void)beginLeftPresentation;
- (void)applyLeftFrame;
- (BOOL)isLeftDocked;
- (void)animateLeftToProgress:(CGFloat)target duration:(NSTimeInterval)duration;
- (void)settleLeftToProgress:(CGFloat)target velocity:(CGFloat)velocity;
- (void)completeLeftAnimationToTarget:(CGFloat)target;
- (void)clampPanelIntoVisibleFrame;
- (void)centerPanelAnimated:(BOOL)animated;
- (void)playGlassSweep;
- (void)animateItemsIn;
- (void)animateCornerPop;
@end

@interface HubPanelController (Content)
- (void)tabBarDidScrollDelta:(NSInteger)delta;
- (NSArray<NSDictionary *> *)filteredItemsFromItems:(NSArray<NSDictionary *> *)items;
- (NSArray<NSDictionary *> *)sortedItemsFromItems:(NSArray<NSDictionary *> *)items;
- (void)searchFieldChanged:(NSSearchField *)sender;
- (void)resetSearch;
- (void)controlTextDidBeginEditing:(NSNotification *)obj;
- (void)controlTextDidEndEditing:(NSNotification *)obj;
- (void)updateRunningIndicators;
- (NSSet<NSString *> *)runningAppPaths;
- (void)tabTapped:(HubTabButton *)sender;
- (void)addTapped:(id)sender;
- (NSString *)effectiveDirectory;
- (void)refreshDirectoryWatcher;
- (void)stopDirectoryWatcher;
- (void)watchedDirectoryDidChange;
- (void)reloadWatchedDirectory;
- (NSArray<NSDictionary *> *)currentDisplayItems;
- (NSArray<NSDictionary *> *)itemsInDirectory:(NSString *)directory;
- (void)updatePathBar;
- (NSString *)workspaceRootFolder;
- (void)applyContentChange;
- (void)enterDirectory:(NSString *)path;
- (NSImage *)chevronImage;
- (NSImage *)starImage;
@end

@interface HubPanelController (Keyboard)
/// 方向键移动选中；返回 YES 表示事件已被处理
- (BOOL)handlePanelKeyDown:(NSEvent *)event;
- (BOOL)control:(NSControl *)control textView:(NSTextView *)textView doCommandBySelector:(SEL)commandSelector;
- (void)moveSelectionByRow:(NSInteger)rowDelta column:(NSInteger)colDelta;
- (void)openSelectedItem;
- (void)updateSelectionVisual;
- (void)scrollSelectedToVisible;
- (NSInteger)gridColumnCount;
- (void)focusSearchField;
- (void)removeSelectedItem;
- (void)refreshDetailBar;
@end

@interface HubPanelController (MenuActions)
- (void)addMenuTapped:(NSButton *)sender;
- (NSMenu *)addMenu;
- (void)addFilesAction:(id)sender;
- (void)renameWorkspaceFromMenu:(NSInteger)index;
- (void)addFilesToWorkspaceFromMenu:(NSInteger)index;
- (void)deleteWorkspaceFromMenu:(NSInteger)index;
- (NSString *)promptNameWithTitle:(NSString *)title defaultName:(NSString *)defaultName hint:(NSString *)hint;
- (void)sizeSliderChanged:(NSSlider *)sender;
- (void)scheduleSizeCommit;
- (void)scheduleStoreSave;
- (void)backTapped:(id)sender;
- (void)bookmarkTapped:(id)sender;
- (void)sortMenuTapped:(NSButton *)sender;
- (NSMenu *)sortMenu;
- (void)sortModeSelected:(NSMenuItem *)sender;
- (BOOL)hasMissingItems;
- (void)cleanMissingItems:(id)sender;
- (void)viewToggleTapped:(NSButton *)sender;
- (void)refreshViewToggleIcon;
- (NSMenu *)hiddenItemsMenu;
- (void)unhideSelected:(NSMenuItem *)sender;
- (BOOL)hasDuplicateItems;
- (void)cleanDuplicateItems:(id)sender;
@end

@interface HubPanelController (DragDrop)
- (void)dragEnteredWithURLs:(NSArray<NSURL *> *)urls;
- (void)dragMovedToPoint:(NSPoint)point;
- (void)updateDropBadgeForTabCreation;
- (void)scheduleSpringLoadForPath:(NSString *)path;
- (void)cancelSpringLoadTimerOnly;
- (void)dragEndedFeedback;
- (void)updateDropBadgeToTarget:(NSString *)targetPath;
- (void)flashBadgeText:(NSString *)text;
- (void)handleDroppedURLs:(NSArray<NSURL *> *)urls;
- (void)transferURLs:(NSArray<NSURL *> *)urls intoDirectory:(NSString *)directory move:(BOOL)move;
@end

@interface HubPanelController (Preview)
/// 用系统 QuickLook 面板预览指定条目（右键入口）
- (void)presentPreviewForItem:(NSDictionary *)item;
/// 键盘空格：预览当前选中条目
- (void)previewSelectedItem;
/// 关闭系统 QuickLook 面板
- (void)closePreviewPanel;
@end
