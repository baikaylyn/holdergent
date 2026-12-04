// 键盘导航：方向键移动选中、回车打开、选中项滚动到可见范围。
// 事件入口由 AppDelegate 的本地按键监听与搜索框 delegate 转发到 handlePanelKeyDown:。

#import "HubPanelControllerInternal.h"

@implementation HubPanelController (Keyboard)

- (NSInteger)gridColumnCount {
    return MAX(1, _grid.columnsCount);
}

/// 按当前下标刷新每个格子的选中描边
- (void)updateSelectionVisual {
    NSArray *views = _grid.subviews;
    for (NSInteger i = 0; i < (NSInteger)views.count; i++) {
        if (![views[i] isKindOfClass:[HubItemView class]]) { continue; }
        [(HubItemView *)views[i] setSelected:(i == _selectedIndex)];
    }
    [self refreshDetailBar];
}

- (NSString *)detailTypeForItem:(NSDictionary *)item {
    if ([item[@"isDir"] boolValue]) { return @"文件夹"; }
    NSString *last = [item[@"path"] lastPathComponent];
    if ([last.pathExtension.lowercaseString isEqualToString:@"app"]) { return @"App"; }
    NSString *ext = last.pathExtension;
    return ext.length > 0 ? ext.uppercaseString : @"文件";
}

- (void)refreshDetailBar {    NSDictionary *item = nil;
    NSInteger count = (NSInteger)_grid.items.count;
    if (_selectedIndex >= 0 && _selectedIndex < count) { item = _grid.items[_selectedIndex]; }

    if (!item) {
        _detailLabel.stringValue = [self isBrowsing] ? @"" : @"选中条目查看类型、大小与位置";
        return;
    }
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    NSString *type = [self detailTypeForItem:item];
    if (type.length) { [parts addObject:type]; }
    NSString *size = HubFormatByteCount([item[@"size"] longLongValue]);
    if (size.length) { [parts addObject:size]; }
    NSNumber *mod = item[@"modifiedAt"];
    if (mod.doubleValue > 0) {
        NSDateFormatter *f = [[NSDateFormatter alloc] init];
        f.dateFormat = @"yyyy-MM-dd HH:mm";
        [parts addObject:[f stringFromDate:[NSDate dateWithTimeIntervalSince1970:mod.doubleValue]]];
    }
    NSString *meta = [parts componentsJoinedByString:@"  ·  "];
    NSString *path = HubDisplayPath(item[@"path"]);
    if (meta.length && path.length) {
        _detailLabel.stringValue = [NSString stringWithFormat:@"%@  ·  %@", meta, path];
    } else {
        _detailLabel.stringValue = meta.length ? meta : path;
    }
}

- (void)moveSelectionByRow:(NSInteger)rowDelta column:(NSInteger)colDelta {
    NSInteger count = (NSInteger)_grid.items.count;
    if (count == 0) { return; }
    NSInteger columns = [self gridColumnCount];
    NSInteger rows = (NSInteger)ceil((double)count / (double)columns);

    NSInteger index;
    if (_selectedIndex < 0) {
        // 首次按方向键：向右 / 下选第一项，向左 / 上选最后一项
        index = (colDelta < 0 || rowDelta < 0) ? count - 1 : 0;
    } else {
        NSInteger row = _selectedIndex / columns;
        NSInteger col = _selectedIndex % columns;
        row += rowDelta;
        col += colDelta;
        col = MIN(MAX(0, col), columns - 1);
        row = MIN(MAX(0, row), rows - 1);
        index = MIN(MAX(0, row * columns + col), count - 1);
    }

    if (index == _selectedIndex) { return; }
    _selectedIndex = index;
    [self updateSelectionVisual];
    [self scrollSelectedToVisible];
}

- (void)scrollSelectedToVisible {
    NSArray *views = _grid.subviews;
    if (_selectedIndex < 0 || _selectedIndex >= (NSInteger)views.count) { return; }
    NSView *view = views[_selectedIndex];
    [view scrollRectToVisible:view.frame];
}

- (void)openSelectedItem {
    NSInteger count = (NSInteger)_grid.items.count;
    if (count == 0) { return; }
    // 无明确选中时回车默认打开第一项（Raycast 式）
    NSInteger index = (_selectedIndex >= 0 && _selectedIndex < count) ? _selectedIndex : 0;
    [self openItem:_grid.items[index]];
}

- (void)focusSearchField {
    [self.panelWindow makeFirstResponder:_searchField];
    [_searchField selectText:nil];
}

- (void)removeSelectedItem {
    NSInteger count = (NSInteger)_grid.items.count;
    if (_selectedIndex < 0 || _selectedIndex >= count) { return; }
    NSDictionary *item = _grid.items[_selectedIndex];
    NSString *identifier = item[@"id"];
    if (identifier.length == 0) { return; }
    [Store.shared removeItemWithID:identifier];
    _selectedIndex = -1;
    [self reloadContentSync];
    [self layoutForCurrentSize];
}

/// 搜索框聚焦时，方向键 / 回车由输入框命令回调兜底转发到网格导航
- (BOOL)control:(NSControl *)control textView:(NSTextView *)textView doCommandBySelector:(SEL)commandSelector {
    if (commandSelector == @selector(moveLeft:))  { [self moveSelectionByRow:0 column:-1]; return YES; }
    if (commandSelector == @selector(moveRight:)) { [self moveSelectionByRow:0 column:1];  return YES; }
    if (commandSelector == @selector(moveUp:))    { [self moveSelectionByRow:-1 column:0]; return YES; }
    if (commandSelector == @selector(moveDown:)) { [self moveSelectionByRow:1 column:0];  return YES; }
    if (commandSelector == @selector(insertNewline:)) { [self openSelectedItem]; return YES; }
    return NO;
}

/// 返回 YES 表示按键已被面板导航处理；Esc / ⌫ 仍由 AppDelegate 监听先行处理。
- (BOOL)handlePanelKeyDown:(NSEvent *)event {
    // ⌫：非浏览态、焦点不在搜索框时移除当前选中条目；浏览态交回监听层返回上一级
    if (event.keyCode == 51) {
        if ([self isBrowsing]) { return NO; }
        if (self.panelWindow.firstResponder == _searchField) { return NO; }
        [self removeSelectedItem];
        return YES;
    }
    switch (event.keyCode) {
        case 123: [self moveSelectionByRow:0 column:-1]; return YES;  // ←
        case 124: [self moveSelectionByRow:0 column:1];  return YES;  // →
        case 125: [self moveSelectionByRow:1 column:0];  return YES;  // ↓
        case 126: [self moveSelectionByRow:-1 column:0]; return YES; // ↑
        case 36:  // 回车（主键盘）
        case 76:  // 回车（小键盘）
            [self openSelectedItem];
            return YES;
        case 49:  // 空格：快速预览（搜索框聚焦时放行输入空格）
            if (self.panelWindow.firstResponder == _searchField) { return NO; }
            [self previewSelectedItem];
            return YES;
        default: return NO;
    }
}

@end
