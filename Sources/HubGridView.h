#pragma once

#import "HGCommon.h"
#import "HubItemView.h"

@interface HubGridView : NSView
@property (nonatomic, copy) NSArray<NSDictionary *> *items;
@property (nonatomic, weak) id<HubPanelActions> controller;
- (void)reflowWithWidth:(CGFloat)width;
- (void)clearHover;
- (HubItemView *)itemViewAtPoint:(NSPoint)point;
- (HubItemView *)highlightDropTargetAtPoint:(NSPoint)point;
@end

