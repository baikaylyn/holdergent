// 由 Sources/HolderGent.m 拆出（期 2，2026-11-25）。逻辑逐行搬运，仅换文件。

#import "HotKeyRecorderView.h"
#import "HGCommon.h"


@implementation HotKeyRecorderView {
    NSString *_text;
}

- (instancetype)initWithFrame:(NSRect)frameRect {
    self = [super initWithFrame:frameRect];
    if (self) {
        self.wantsLayer = YES;
        self.layer.cornerRadius = 12.0;
        if ([self.layer respondsToSelector:@selector(setCornerCurve:)]) {
            self.layer.cornerCurve = kCACornerCurveContinuous;
        }
        self.layer.borderWidth = 1.0;
        self.layer.borderColor = [NSColor colorWithWhite:1.0 alpha:0.18].CGColor;
        self.layer.backgroundColor = [NSColor colorWithWhite:1.0 alpha:0.06].CGColor;
        _text = @"点击这里，然后按下组合键";
    }
    return self;
}

- (BOOL)acceptsFirstResponder { return YES; }

- (BOOL)becomeFirstResponder {
    if (!self.hasCapture) { _text = @"按下组合键…"; }
    [self setNeedsDisplay:YES];
    return YES;
}

- (void)drawRect:(NSRect)dirtyRect {
    NSFont *font = self.hasCapture ? [NSFont systemFontOfSize:22 weight:NSFontWeightMedium]
                                   : [NSFont systemFontOfSize:12 weight:NSFontWeightRegular];
    NSColor *color = self.hasCapture ? [NSColor labelColor] : [NSColor secondaryLabelColor];
    NSDictionary *attributes = @{ NSFontAttributeName: font, NSForegroundColorAttributeName: color };
    NSSize size = [_text sizeWithAttributes:attributes];
    NSPoint point = NSMakePoint((NSWidth(self.bounds) - size.width) / 2.0,
                                (NSHeight(self.bounds) - size.height) / 2.0);
    [_text drawAtPoint:point withAttributes:attributes];
}

- (void)setInitialKeyCode:(UInt32)keyCode modifiers:(UInt32)modifiers {
    self.capturedKeyCode = keyCode;
    self.capturedModifiers = modifiers;
    self.hasCapture = YES;
    _text = HubHotKeyDisplayString(keyCode, modifiers);
    [self setNeedsDisplay:YES];
}

- (void)mouseDown:(NSEvent *)event {
    [self.window makeFirstResponder:self];
    [self setNeedsDisplay:YES];
}

// ⌘ 组合会先被当作菜单快捷键路由，keyDown 收不到，必须在这里截住
- (BOOL)performKeyEquivalent:(NSEvent *)event {
    if (event.type == NSEventTypeKeyDown) {
        return [self handleKeyEvent:event];
    }
    return [super performKeyEquivalent:event];
}

- (void)keyDown:(NSEvent *)event {
    if (![self handleKeyEvent:event]) {
        [super keyDown:event];
    }
}

- (BOOL)handleKeyEvent:(NSEvent *)event {
    NSUInteger flags = event.modifierFlags & (NSEventModifierFlagCommand | NSEventModifierFlagOption | NSEventModifierFlagControl | NSEventModifierFlagShift);
    if (event.keyCode == kVK_Escape && flags == 0) {
        [NSApp stopModalWithCode:NSModalResponseCancel];
        return YES;
    }
    if ((event.keyCode == kVK_Return || event.keyCode == kVK_ANSI_KeypadEnter) && flags == 0) {
        [NSApp stopModalWithCode:NSModalResponseOK];
        return YES;
    }
    UInt32 carbon = 0;
    if (flags & NSEventModifierFlagCommand) { carbon |= cmdKey; }
    if (flags & NSEventModifierFlagOption) { carbon |= optionKey; }
    if (flags & NSEventModifierFlagControl) { carbon |= controlKey; }
    if (flags & NSEventModifierFlagShift) { carbon |= shiftKey; }

    BOOL functionKey = HubKeyIsFunctionKey((UInt32)event.keyCode);
    if (carbon == 0 && !functionKey) {
        NSBeep();
        _text = @"字母/数字需要修饰键；F 键可单独使用";
        [self setNeedsDisplay:YES];
        return YES;
    }

    self.capturedKeyCode = (UInt32)event.keyCode;
    self.capturedModifiers = carbon;
    self.hasCapture = YES;
    _text = HubHotKeyDisplayWithName(HubKeyName((UInt32)event.keyCode, event.charactersIgnoringModifiers), carbon);
    [self setNeedsDisplay:YES];
    return YES;
}

@end

