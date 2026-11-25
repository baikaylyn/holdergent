#pragma once

#import "HGCommon.h"

@interface HubTabButton : NSButton
@property (nonatomic, assign, getter=isSelectedTab) BOOL selectedTab;
- (instancetype)initWithTitle:(NSString *)title tag:(NSInteger)tag target:(id)target action:(SEL)action;
@end

