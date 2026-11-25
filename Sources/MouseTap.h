#pragma once

#import "HGCommon.h"

@interface MouseTap : NSObject
@property (nonatomic, assign) NSTimeInterval holdDelay;
@property (nonatomic, copy) void (^onHold)(void);
@property (nonatomic, copy) void (^onTap)(void);
@property (nonatomic, copy) void (^onDoubleTapOption)(void);
- (BOOL)start;
- (void)stop;
- (void)reenable;
- (void)beginHold;
- (BOOL)endHold;
+ (BOOL)isTrusted;
+ (void)requestPermission;
@end

