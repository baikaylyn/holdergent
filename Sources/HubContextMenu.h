#pragma once

#import <Cocoa/Cocoa.h>

typedef void (^HubContextMenuHandler)(void);

/// 自绘右键菜单的一行（替代系统 NSMenu，外观参考 ClearGent 深色实心卡片菜单）
@interface HubContextMenuItem : NSObject
@property (nonatomic, copy, readonly) NSString *title;
@property (nonatomic, copy, readonly) NSString *symbol;
@property (nonatomic, copy, readonly) NSString *detail;       // 右侧小字（快捷键等），可为 nil
@property (nonatomic, assign, readonly, getter=isDestructive) BOOL destructive;
@property (nonatomic, assign, getter=isEnabled) BOOL enabled;
@property (nonatomic, assign, readonly, getter=isSeparator) BOOL separator;
@property (nonatomic, copy, readonly) HubContextMenuHandler handler;

+ (instancetype)itemWithTitle:(NSString *)title
                       symbol:(NSString *)symbol
                      handler:(HubContextMenuHandler)handler;
+ (instancetype)itemWithTitle:(NSString *)title
                       symbol:(NSString *)symbol
                      detail:(NSString *)detail
                  destructive:(BOOL)destructive
                      handler:(HubContextMenuHandler)handler;
+ (instancetype)disabledItemWithTitle:(NSString *)title symbol:(NSString *)symbol;
+ (instancetype)separatorItem;
@end

/// 自绘右键菜单：深色实心渐变卡片 + 细描边 + SF Symbol + 悬停药丸与强调条
@interface HubContextMenu : NSObject
/// 弹出菜单。point 是菜单左上角的候选屏幕坐标（左下原点），越界会自动夹回屏幕。
+ (void)popUpItems:(NSArray<HubContextMenuItem *> *)items
            header:(NSString *)headerTitle
            detail:(NSString *)headerDetail
     atScreenPoint:(NSPoint)point;
+ (BOOL)isShowing;
+ (void)dismiss;
/// 计算菜单尺寸（行高 32 / 分隔 13 / 头部 42，宽度 236–360，超长截断）
+ (NSSize)sizeForItems:(NSArray<HubContextMenuItem *> *)items
                header:(NSString *)headerTitle
                detail:(NSString *)headerDetail;
@end

/// 以下视图公开给离屏自检渲染用（正常由 HubContextMenu 内部创建）
@interface HubContextMenuPanelView : NSView
@end

@interface HubContextMenuHeaderView : NSView
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *detail;
@end

@interface HubContextMenuSeparatorView : NSView
@end

@interface HubContextMenuRowView : NSView
@property (nonatomic, strong, readonly) HubContextMenuItem *item;
@property (nonatomic, copy) void (^onActivate)(HubContextMenuItem *item);
- (instancetype)initWithItem:(HubContextMenuItem *)item;
/// 测试专用：强制进入悬停态
- (void)setHoveredForTest:(BOOL)hovered;
@end