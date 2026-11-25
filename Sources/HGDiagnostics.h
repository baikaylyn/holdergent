#pragma once

#import <Foundation/Foundation.h>

/// Store 自检（18 项，只走临时目录）
int HGStoreSelfTest(void);
/// 角标金标渲染 + 8 项断言；path 为空只跑断言
int HUBRenderHandleSheet(NSString *path);
