// 由 Sources/HolderGent.m 拆出（期 2，2026-11-25）。逻辑逐行搬运，仅换文件。

#import "HotKeyCenter.h"
#import "HGCommon.h"

static OSStatus hotKeyHandler(EventHandlerCallRef nextHandler, EventRef event, void *userData) {
    HotKeyCenter *center = (__bridge HotKeyCenter *)userData;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (center.onTrigger) { center.onTrigger(); }
    });
    return noErr;
}
@implementation HotKeyCenter {
    EventHotKeyRef _hotKeyRef;
    EventHandlerRef _handlerRef;
}

- (BOOL)registerWithKeyCode:(UInt32)keyCode modifiers:(UInt32)modifiers {
    [self unregister];

    EventTypeSpec spec = { kEventClassKeyboard, kEventHotKeyPressed };
    OSStatus status = InstallEventHandler(GetApplicationEventTarget(),
                                          hotKeyHandler,
                                          1,
                                          &spec,
                                          (__bridge void *)self,
                                          &_handlerRef);
    if (status != noErr) { return NO; }

    EventHotKeyID hotKeyID = { 'WHUB', 1 };
    status = RegisterEventHotKey(keyCode,
                                 modifiers,
                                 hotKeyID,
                                 GetApplicationEventTarget(),
                                 0,
                                 &_hotKeyRef);
    if (status != noErr) {
        [self unregister];
        return NO;
    }
    return YES;
}

- (void)unregister {
    if (_hotKeyRef) { UnregisterEventHotKey(_hotKeyRef); _hotKeyRef = NULL; }
    if (_handlerRef) { RemoveEventHandler(_handlerRef); _handlerRef = NULL; }
}

@end

