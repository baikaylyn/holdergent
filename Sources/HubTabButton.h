#pragma once

#import "HGCommon.h"
#import "HubContextMenu.h"

@interface HubTabButton : NSButton
@property (nonatomic, assign, getter=isSelectedTab) BOOL selectedTab;
/// 右键菜单条目（自绘菜单，由 HubPanelController 按分类构造）
@property (nonatomic, copy) NSArray<HubContextMenuItem *> *contextMenuItems;
- (instancetype)initWithTitle:(NSString *)title tag:(NSInteger)tag target:(id)target action:(SEL)action;
@end

