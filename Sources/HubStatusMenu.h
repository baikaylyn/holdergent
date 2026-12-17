#pragma once

#import <Cocoa/Cocoa.h>
#import "HubContextMenu.h"

/// 状态栏自绘下拉菜单（替代系统 NSMenu，外观与右键菜单一致：ClearGent 风格深色实心卡片）。
/// 支持分组行点开右侧飞出子面板（最多三级），带勾选态、快捷键小字、危险项暖橙红。
@interface HubStatusMenu : NSObject
/// 在状态项按钮窗口下方展开或收起（anchorFrame 为按钮窗口的屏幕坐标）
+ (void)toggleAnchoredToWindowFrame:(NSRect)anchorFrame
                              items:(NSArray<HubContextMenuItem *> *)items
                             header:(NSString *)headerTitle
                             detail:(NSString *)headerDetail;
+ (BOOL)isShowing;
+ (void)dismiss;
@end