#pragma once

#import "HGCommon.h"

/// 一条全局热键绑定的内部记录
@interface HotKeyBinding : NSObject
/// 绑定归属：`@"__panel__"` 为全局呼出热键；其余为条目 ID
@property (nonatomic, copy) NSString *ownerID;
@property (nonatomic, assign) UInt32 keyCode;
@property (nonatomic, assign) UInt32 modifiers;
@property (nonatomic, copy) void (^trigger)(void);
@property (nonatomic, assign) EventHotKeyRef hotKeyRef;
/// EventHotKeyID.id，用于在回调里反查归属
@property (nonatomic, assign) UInt32 sequence;
@end

@interface HotKeyCenter : NSObject
/// 全局呼出热键回调（兼容旧接线；条目绑定用 registerOwner:trigger:）
@property (nonatomic, copy) void (^onTrigger)(void);

/// 注册 / 更新某 owner 的全局热键；返回 NO 表示组合键冲突或注册失败
/// @param ownerID 归属标识；`@"__panel__"` 表示全局呼出
/// @param trigger 触发动作；传 nil 时回退 onTrigger
- (BOOL)registerOwner:(NSString *)ownerID
              keyCode:(UInt32)keyCode
            modifiers:(UInt32)modifiers
              trigger:(void (^)(void))trigger;

/// 注销指定 owner 的绑定
- (void)unregisterOwner:(NSString *)ownerID;

/// 注销全部条目绑定（保留全局呼出热键），用于内容刷新后按 Store 重算
- (void)unregisterItemBindings;

/// 注销全部绑定
- (void)unregisterAll;

/// 查某组合键当前被哪个 owner 占用；未占用返回 nil
- (NSString *)ownerOccupyingKeyCode:(UInt32)keyCode modifiers:(UInt32)modifiers;
@end
