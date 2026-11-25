#pragma once

#import "HGCommon.h"

@interface HotKeyCenter : NSObject
@property (nonatomic, copy) void (^onTrigger)(void);
- (BOOL)registerWithKeyCode:(UInt32)keyCode modifiers:(UInt32)modifiers;
- (void)unregister;
@end

