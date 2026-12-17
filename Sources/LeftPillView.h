#pragma once

#import "HGCommon.h"

/// 左侧抽屉把手：贴屏幕左缘中部的竖向药丸，独立于左下角 L 形角标。
/// 点击开合抽屉，向右拖动按进度把抽屉拉出来（0…1）。
@interface LeftPillView : NSView
@property (nonatomic, copy) void (^onPull)(CGFloat progress);
@property (nonatomic, copy) void (^onCommit)(BOOL open);
@property (nonatomic, copy) void (^onTap)(void);
@property (nonatomic, copy) BOOL (^isOpenProvider)(void);
@property (nonatomic, copy) void (^onHoverChange)(BOOL hovered);
/// 测试专用：强制悬停态
- (void)setHoveredForTest:(BOOL)hovered;
@end