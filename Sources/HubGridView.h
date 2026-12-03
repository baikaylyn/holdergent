#pragma once

#import "HGCommon.h"
#import "HubItemView.h"

@interface HubGridView : NSView
@property (nonatomic, copy) NSArray<NSDictionary *> *items;
@property (nonatomic, weak) id<HubPanelActions> controller;
/// 当前网格列数（键盘导航按行列移动用）
@property (nonatomic, assign) NSInteger columnsCount;
- (void)reflowWithWidth:(CGFloat)width;
- (void)clearHover;
- (HubItemView *)itemViewAtPoint:(NSPoint)point;
- (HubItemView *)highlightDropTargetAtPoint:(NSPoint)point;
@end

