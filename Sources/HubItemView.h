#pragma once

#import "HGCommon.h"

@interface HubItemView : NSView <NSDraggingSource>
@property (nonatomic, strong) NSDictionary *item;
@property (nonatomic, weak) id<HubPanelActions> controller;
@property (nonatomic, strong) NSImageView *iconView;
@property (nonatomic, strong) NSTextField *label;
@property (nonatomic, assign, readonly, getter=isHovered) BOOL hovered;
@property (nonatomic, assign, readonly, getter=isDropTarget) BOOL dropTarget;
- (void)setHovered:(BOOL)hovered animated:(BOOL)animated;
- (void)setDropTarget:(BOOL)target;
/// 这个格子是不是「能进去看」的文件夹
- (BOOL)isBrowsable;
/// 跟着 HubIconScale() 重新算字号与内部布局（滑动滑轨时逐格调用）
- (void)applyIconScale;
/// 抽屉打开时的逐个淡入
- (void)animateInWithDelay:(NSTimeInterval)delay;
- (instancetype)initWithItem:(NSDictionary *)item controller:(id<HubPanelActions>)controller;
@end

