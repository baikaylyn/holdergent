#pragma once

#import "HGCommon.h"

@interface LeftHandleView : NSView
@property (nonatomic, copy) void (^onPull)(CGFloat progress);
@property (nonatomic, copy) void (^onCommit)(BOOL open);
/// 单纯点击（没拖动）：由外部按当前呼出方式决定「浮现面板」还是「切换抽屉」
@property (nonatomic, copy) void (^onTap)(void);
@property (nonatomic, copy) BOOL (^isOpenProvider)(void);
/// ⌥ 拖动角标改大小：实时回调新的 scale（0.7…1.8）
@property (nonatomic, copy) void (^onScaleChange)(CGFloat scale);
@property (nonatomic, assign) CGFloat handleScale;
/// 测试专用：强制悬停态，供离屏渲染金标
- (void)setHoveredForTest:(BOOL)hovered;
@end

