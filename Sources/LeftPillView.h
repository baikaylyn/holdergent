#pragma once

#import "HGCommon.h"

/// 左侧抽屉把手：贴屏幕左缘中部的竖向药丸，独立于左下角 L 形角标。
/// 点击开合抽屉；向右拖动时抽屉 1:1 跟手平移（进度 = 拖动距离 / 面板宽度），松手按甩动速度与位置吸附开合。
@interface LeftPillView : NSView
@property (nonatomic, copy) void (^onPull)(CGFloat progress);
/// 松手吸附：open 目标状态，progressVelocity 以进度/秒为单位的甩动速度（向右为正）
@property (nonatomic, copy) void (^onCommit)(BOOL open, CGFloat progressVelocity);
@property (nonatomic, copy) void (^onTap)(void);
@property (nonatomic, copy) BOOL (^isOpenProvider)(void);
/// 抽屉可拖行程（pt），即面板宽度；缺省 420
@property (nonatomic, copy) CGFloat (^travelProvider)(void);
@property (nonatomic, copy) void (^onHoverChange)(BOOL hovered);
/// 测试专用：强制悬停态 / 拖拽态
- (void)setHoveredForTest:(BOOL)hovered;
- (void)setDraggingForTest:(BOOL)dragging;
@end