#pragma once

#import "HGCommon.h"

/// zoneSegment：
/// 0 = 展示视图（画完整 L 形，挂在全穿透面板上，不接收鼠标）
/// 1 = 竖直臂热区（窄竖条，接收点击 / 拖拽）
/// 2 = 水平臂热区（窄横条，接收点击 / 拖拽）
@interface LeftHandleView : NSView
@property (nonatomic, copy) void (^onPull)(CGFloat progress);
@property (nonatomic, copy) void (^onCommit)(BOOL open);
/// 单纯点击（没拖动）：由外部按当前呼出方式决定「浮现面板」还是「切换抽屉」
@property (nonatomic, copy) void (^onTap)(void);
@property (nonatomic, copy) BOOL (^isOpenProvider)(void);
/// ⌥ 拖动角标改大小：实时回调新的 scale（0.7…1.8）
@property (nonatomic, copy) void (^onScaleChange)(CGFloat scale);
/// 悬停态变化回调（仅热区视图触发），外部联动展示视图高亮
@property (nonatomic, copy) void (^onHoverChange)(BOOL hovered);
@property (nonatomic, assign) CGFloat handleScale;
@property (nonatomic, assign) NSInteger zoneSegment;
/// 测试专用：强制悬停态，供离屏渲染金标
- (void)setHoveredForTest:(BOOL)hovered;
@end
