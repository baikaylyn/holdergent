// 由 Sources/HolderGent.m 拆出（期 2，2026-11-25）。逻辑逐行搬运，仅换文件。

#import "MouseTap.h"
#import "Store.h"
#import "HGCommon.h"


@implementation MouseTap {
    CFMachPortRef _tap;
    CFRunLoopSourceRef _source;
    NSTimer *_holdTimer;
    BOOL _pendingDown;
    BOOL _didTrigger;
    CFTimeInterval _optionDownAt;
    CFTimeInterval _lastOptionTapAt;
    BOOL _optionDirty;
}

static CGEventRef wheelTapCallback(CGEventTapProxy proxy, CGEventType type, CGEventRef event, void *refcon) {
    MouseTap *monitor = (__bridge MouseTap *)refcon;

    if (type == kCGEventTapDisabledByTimeout || type == kCGEventTapDisabledByUserInput) {
        [monitor reenable];
        return event;
    }
    if (type == kCGEventFlagsChanged) {
        BOOL optionDown = (CGEventGetFlags(event) & kCGEventFlagMaskAlternate) != 0;
        [monitor handleOptionFlags:optionDown at:CACurrentMediaTime()];
        return event;
    }
    if (type == kCGEventKeyDown || type == kCGEventLeftMouseDown || type == kCGEventRightMouseDown) {
        [monitor noteOtherInput];
        return event;
    }
    if (type != kCGEventOtherMouseDown && type != kCGEventOtherMouseUp) { return event; }
    if (CGEventGetIntegerValueField(event, kCGMouseEventButtonNumber) != 2) { return event; }

    if (type == kCGEventOtherMouseDown) {
        if (!Store.shared.middleClickEnabled) { return event; }
        if (Store.shared.requiresOption && !(CGEventGetFlags(event) & kCGEventFlagMaskAlternate)) {
            return event;
        }
        [monitor beginHold];
        return NULL;
    }
    return [monitor endHold] ? NULL : event;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _holdDelay = 0.28;
    }
    return self;
}

- (void)reenable {
    if (_tap) { CGEventTapEnable(_tap, true); }
}

- (void)handleOptionFlags:(BOOL)down at:(CFTimeInterval)now {
    if (down) {
        _optionDownAt = now;
        _optionDirty = NO;
        return;
    }
    if (_optionDownAt <= 0) { return; }
    BOOL clean = !_optionDirty && (now - _optionDownAt) < 0.45;
    _optionDownAt = 0;
    if (!clean) { return; }

    if (now - _lastOptionTapAt < 0.45) {
        _lastOptionTapAt = 0;
        if (Store.shared.doubleTapOptionEnabled && self.onDoubleTapOption) {
            dispatch_async(dispatch_get_main_queue(), ^{ self.onDoubleTapOption(); });
        }
    } else {
        _lastOptionTapAt = now;
    }
}

- (void)noteOtherInput {
    if (_optionDownAt > 0) { _optionDirty = YES; }
}

- (void)beginHold {
    [_holdTimer invalidate];
    _pendingDown = YES;
    _didTrigger = NO;
    __weak typeof(self) weakSelf = self;
    _holdTimer = [NSTimer timerWithTimeInterval:_holdDelay repeats:NO block:^(NSTimer *timer) {
        MouseTap *strongSelf = weakSelf;
        if (!strongSelf || !strongSelf->_pendingDown || strongSelf->_didTrigger) { return; }
        strongSelf->_didTrigger = YES;
        if (strongSelf.onHold) { strongSelf.onHold(); }
    }];
    [[NSRunLoop mainRunLoop] addTimer:_holdTimer forMode:NSRunLoopCommonModes];
}

- (BOOL)endHold {
    [_holdTimer invalidate];
    _holdTimer = nil;
    if (!_pendingDown) { return NO; }
    _pendingDown = NO;
    BOOL wasLongPress = _didTrigger;
    _didTrigger = NO;
    if (!wasLongPress && self.onTap) { self.onTap(); }
    return YES;
}

- (BOOL)start {
    if (_tap) { return YES; }
    CGEventMask mask = CGEventMaskBit(kCGEventOtherMouseDown) | CGEventMaskBit(kCGEventOtherMouseUp)
        | CGEventMaskBit(kCGEventFlagsChanged) | CGEventMaskBit(kCGEventKeyDown)
        | CGEventMaskBit(kCGEventLeftMouseDown) | CGEventMaskBit(kCGEventRightMouseDown);
    _tap = CGEventTapCreate(kCGSessionEventTap,
                            kCGHeadInsertEventTap,
                            kCGEventTapOptionDefault,
                            mask,
                            wheelTapCallback,
                            (__bridge void *)self);
    if (!_tap) { return NO; }
    _source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, _tap, 0);
    CFRunLoopAddSource(CFRunLoopGetMain(), _source, kCFRunLoopCommonModes);
    CGEventTapEnable(_tap, true);
    return YES;
}

- (void)stop {
    if (_tap) { CGEventTapEnable(_tap, false); }
    if (_source) { CFRunLoopRemoveSource(CFRunLoopGetMain(), _source, kCFRunLoopCommonModes); }
    if (_source) { CFRelease(_source); _source = NULL; }
    if (_tap) { CFRelease(_tap); _tap = NULL; }
}

+ (BOOL)isTrusted {
    return AXIsProcessTrusted();
}

+ (void)requestPermission {
    NSDictionary *options = @{ (__bridge NSString *)kAXTrustedCheckOptionPrompt: @YES };
    AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)options);
    NSURL *url = [NSURL URLWithString:@"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"];
    if (url) { [[NSWorkspace sharedWorkspace] openURL:url]; }
}

@end

