// 由 Sources/HolderGent.m 拆出（期 2，2026-11-25）。逻辑逐行搬运，仅换文件。

#import "HubTabButton.h"
#import "HGCommon.h"


@implementation HubTabButton {
    NSTrackingArea *_area;
    BOOL _hovered;
}

- (instancetype)initWithTitle:(NSString *)title tag:(NSInteger)tag target:(id)target action:(SEL)action {
    self = [super initWithFrame:NSZeroRect];
    if (!self) { return nil; }
    self.title = title;
    self.bordered = NO;
    self.bezelStyle = NSBezelStyleInline;
    self.font = [NSFont systemFontOfSize:12.5 weight:NSFontWeightMedium];
    self.alignment = NSTextAlignmentCenter;
    self.tag = tag;
    self.target = target;
    self.action = action;
    self.wantsLayer = YES;
    self.layer.cornerRadius = 15.0;
    if ([self.layer respondsToSelector:@selector(setCornerCurve:)]) {
        self.layer.cornerCurve = kCACornerCurveContinuous;
    }
    [self updateAppearanceAnimated:NO];
    return self;
}

- (void)setSelectedTab:(BOOL)selectedTab {
    if (_selectedTab == selectedTab) { return; }
    _selectedTab = selectedTab;
    [self updateAppearanceAnimated:YES];
}

- (NSSize)intrinsicContentSize {
    NSSize base = [super intrinsicContentSize];
    return NSMakeSize(base.width + 28.0, 30.0);
}

- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (_area) { [self removeTrackingArea:_area]; }
    _area = [[NSTrackingArea alloc] initWithRect:self.bounds
                                         options:(NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways | NSTrackingInVisibleRect)
                                           owner:self
                                        userInfo:nil];
    [self addTrackingArea:_area];
}

- (void)mouseEntered:(NSEvent *)event {
    _hovered = YES;
    [self updateAppearanceAnimated:YES];
}

- (void)mouseExited:(NSEvent *)event {
    _hovered = NO;
    [self updateAppearanceAnimated:YES];
}

/// 右键弹自绘菜单（重命名 / 添加文件 / 删除）
- (void)rightMouseDown:(NSEvent *)event {
    if (self.contextMenuItems.count == 0) { return; }
    NSPoint mouse = [NSEvent mouseLocation];
    [HubContextMenu popUpItems:self.contextMenuItems
                        header:self.title
                        detail:nil
                 atScreenPoint:NSMakePoint(mouse.x + 4.0, mouse.y - 2.0)];
}

- (void)updateAppearanceAnimated:(BOOL)animated {
    NSColor *textColor = self.selectedTab
        ? HubTextPrimary()
        : (_hovered ? HubTextPrimary() : HubTextSecondary());
    self.attributedTitle = [[NSAttributedString alloc] initWithString:(self.title ?: @"")
                                                           attributes:@{
        NSForegroundColorAttributeName: textColor,
        NSFontAttributeName: [NSFont systemFontOfSize:12.5 weight:NSFontWeightMedium]
    }];

    NSColor *background = self.selectedTab
        ? [HubAccentTeal() colorWithAlphaComponent:0.12]
        : ([NSColor colorWithWhite:1.0 alpha:(_hovered ? 0.08 : 0.04)]);
    NSColor *borderColor = self.selectedTab
        ? [HubAccentTeal() colorWithAlphaComponent:0.45]
        : [NSColor clearColor];

    [CATransaction begin];
    [CATransaction setAnimationDuration:animated ? 0.2 : 0.0];
    [CATransaction setAnimationTimingFunction:[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut]];
    self.layer.backgroundColor = background.CGColor;
    self.layer.borderWidth = self.selectedTab ? 1.0 : 0.0;
    self.layer.borderColor = borderColor.CGColor;
    [CATransaction commit];
}

@end

