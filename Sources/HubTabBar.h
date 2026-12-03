#pragma once

#import <Cocoa/Cocoa.h>

@protocol HubTabBarDelegate;

/// 分类页签栏：在页签区横滚 / 竖滑时切换上一个 / 下一个分类
@interface HubTabBar : NSStackView
@property (nonatomic, weak) id<HubTabBarDelegate> tabDelegate;
@end

@protocol HubTabBarDelegate <NSObject>
/// delta 为 +1 切到下一个分类，-1 切到上一个
- (void)tabBarDidScrollDelta:(NSInteger)delta;
@end
