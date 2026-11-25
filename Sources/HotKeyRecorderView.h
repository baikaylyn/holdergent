#pragma once

#import "HGCommon.h"

@interface HotKeyRecorderView : NSView
@property (nonatomic, assign) UInt32 capturedKeyCode;
@property (nonatomic, assign) UInt32 capturedModifiers;
@property (nonatomic, assign) BOOL hasCapture;
- (void)setInitialKeyCode:(UInt32)keyCode modifiers:(UInt32)modifiers;
@end

