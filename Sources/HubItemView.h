#pragma once

#import "HGCommon.h"

@interface HubItemView : NSView <NSDraggingSource>
@property (nonatomic, strong) NSDictionary *item;
@property (nonatomic, weak) id<HubPanelActions> controller;
@property (nonatomic, strong) NSImageView *iconView;
@property (nonatomic, strong) NSTextField *label;
/// 副标题：类型 / 大小 / 已丢失
@property (nonatomic, strong) NSTextField *subLabel;
/// 列表视图模式：图标在左、名称与副标题在右
@property (nonatomic, assign) BOOL listMode;
/// 运行中指示点（仅 .app 条目显示）
@property (nonatomic, strong) NSView *runningDot;
@property (nonatomic, assign, readonly, getter=isHovered) BOOL hovered;
@property (nonatomic, assign, readonly, getter=isDropTarget) BOOL dropTarget;
@property (nonatomic, assign, readonly, getter=isSelected) BOOL selected;
- (void)setHovered:(BOOL)hovered animated:(BOOL)animated;
- (void)setDropTarget:(BOOL)target;
/// 键盘导航选中态（方向键移动 / 回车打开）
- (void)setSelected:(BOOL)selected;
/// 标记对应 App 是否正在运行（仅 .app 生效）
- (void)setRunning:(BOOL)running;
/// 这个格子是不是「能进去看」的文件夹
- (BOOL)isBrowsable;
/// 源文件是否已不存在
- (BOOL)isMissing;
/// 条目是否已置顶
- (BOOL)isPinned;
/// 跟着 HubIconScale() 重新算字号与内部布局（滑动滑轨时逐格调用）
- (void)applyIconScale;
/// 抽屉打开时的逐个淡入
- (void)animateInWithDelay:(NSTimeInterval)delay;
- (instancetype)initWithItem:(NSDictionary *)item controller:(id<HubPanelActions>)controller;
@end

