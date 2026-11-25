#pragma once

#import "HGCommon.h"

@interface DropEffectView : NSVisualEffectView
@property (nonatomic, copy) void (^onFiles)(NSArray<NSURL *> *urls);
@property (nonatomic, copy) void (^onDragEnter)(NSArray<NSURL *> *urls);
@property (nonatomic, copy) void (^onDragMove)(NSPoint point);
@property (nonatomic, copy) void (^onDragExit)(void);
@property (nonatomic, copy) void (^onLiveResize)(void);
@property (nonatomic, copy) void (^onResizeFinished)(NSSize finalSize);
@end

