// QuickLook 系统浮层预览：空格 / 右键「快速预览」触发，方向键在当前网格条目间翻页。

#import "HubPanelControllerInternal.h"
@import QuickLookUI;

@implementation HubPanelController (Preview)

- (void)presentPreviewForItem:(NSDictionary *)item {
    NSString *path = item[@"path"];
    if (![path isKindOfClass:[NSString class]] || path.length == 0) { return; }
    if (![[NSFileManager defaultManager] fileExistsAtPath:path]) { NSBeep(); return; }

    // 可预览列表：当前网格中真实存在的条目，预览里方向键在它们之间翻页
    NSMutableArray<NSURL *> *urls = [NSMutableArray array];
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSDictionary *it in _grid.items) {
        NSString *p = it[@"path"];
        if ([p isKindOfClass:[NSString class]] && p.length > 0 && [fm fileExistsAtPath:p]) {
            [urls addObject:[NSURL fileURLWithPath:p]];
        }
    }
    if (urls.count == 0) { return; }
    _previewURLs = urls;

    NSInteger startIndex = 0;
    for (NSInteger i = 0; i < (NSInteger)_previewURLs.count; i++) {
        if ([_previewURLs[i].path isEqualToString:path]) { startIndex = i; break; }
    }

    QLPreviewPanel *panel = [QLPreviewPanel sharedPreviewPanel];
    panel.dataSource = self;
    panel.delegate = self;
    [panel reloadData];
    panel.currentPreviewItemIndex = startIndex;
    [NSApp activateIgnoringOtherApps:YES];
    [panel makeKeyAndOrderFront:nil];
}

- (void)previewSelectedItem {
    NSInteger count = (NSInteger)_grid.items.count;
    if (count == 0) { return; }
    NSInteger index = (_selectedIndex >= 0 && _selectedIndex < count) ? _selectedIndex : 0;
    [self presentPreviewForItem:_grid.items[index]];
}

- (void)closePreviewPanel {
    if ([QLPreviewPanel sharedPreviewPanelExists]) {
        [[QLPreviewPanel sharedPreviewPanel] orderOut:nil];
    }
}

@end
