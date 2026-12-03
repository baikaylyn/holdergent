// 多绑定全局热键注册表：每条绑定独立 EventHotKeyRef + 唯一 EventHotKeyID，
// 回调按 sequence 反查归属触发对应动作。全局呼出热键归属 `__panel__`，条目绑定用条目 ID。

#import "HotKeyCenter.h"
#import "HGCommon.h"

static NSString *const HubPanelHotKeyOwner = @"__panel__";
static const UInt32 HubHotKeySignature = 'WHUB';
static const UInt32 HubPanelSequence = 1;

@interface HotKeyCenter ()
@property (nonatomic, strong) NSMutableDictionary<NSString *, HotKeyBinding *> *bindings;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, HotKeyBinding *> *bySequence;
@property (nonatomic, assign) EventHandlerRef handlerRef;
@property (nonatomic, assign) UInt32 nextItemSequence;
- (void)fireBindingWithSequence:(UInt32)sequence;
@end

static OSStatus hotKeyHandler(EventHandlerCallRef nextHandler, EventRef event, void *userData) {
    HotKeyCenter *center = (__bridge HotKeyCenter *)userData;
    EventHotKeyID hkID;
    GetEventParameter(event, kEventParamDirectObject, typeEventHotKeyID, NULL, sizeof(hkID), NULL, &hkID);
    dispatch_async(dispatch_get_main_queue(), ^{
        [center fireBindingWithSequence:hkID.id];
    });
    return noErr;
}

@implementation HotKeyBinding
@end

@implementation HotKeyCenter

- (instancetype)init {
    self = [super init];
    if (self) {
        _bindings = [NSMutableDictionary dictionary];
        _bySequence = [NSMutableDictionary dictionary];
        _nextItemSequence = HubPanelSequence + 1;
    }
    return self;
}

- (void)dealloc {
    [self unregisterAll];
}

- (BOOL)installEventHandler {
    if (self.handlerRef) { return YES; }
    EventTypeSpec spec = { kEventClassKeyboard, kEventHotKeyPressed };
    OSStatus status = InstallEventHandler(GetApplicationEventTarget(),
                                          hotKeyHandler,
                                          1,
                                          &spec,
                                          (__bridge void *)self,
                                          &_handlerRef);
    return status == noErr;
}

- (BOOL)registerOwner:(NSString *)ownerID
              keyCode:(UInt32)keyCode
            modifiers:(UInt32)modifiers
              trigger:(void (^)(void))trigger {
    if (ownerID.length == 0) { return NO; }
    if (keyCode == 0 || modifiers == 0) { return NO; }

    // 同 owner 旧绑定先注销，便于覆盖更新
    [self unregisterOwner:ownerID];

    // 内部冲突：同一组合键只能绑一条（全局呼出与条目互斥）
    NSString *occupied = [self ownerOccupyingKeyCode:keyCode modifiers:modifiers];
    if (occupied && ![occupied isEqualToString:ownerID]) { return NO; }

    if (![self installEventHandler]) { return NO; }

    HotKeyBinding *binding = [[HotKeyBinding alloc] init];
    binding.ownerID = ownerID;
    binding.keyCode = keyCode;
    binding.modifiers = modifiers;
    binding.trigger = trigger;

    if ([ownerID isEqualToString:HubPanelHotKeyOwner]) {
        binding.sequence = HubPanelSequence;
    } else {
        binding.sequence = self.nextItemSequence;
        self.nextItemSequence += 1;
    }

    EventHotKeyID hotKeyID = { HubHotKeySignature, binding.sequence };
    EventHotKeyRef ref = NULL;
    OSStatus status = RegisterEventHotKey(keyCode,
                                           modifiers,
                                           hotKeyID,
                                           GetApplicationEventTarget(),
                                           0,
                                           &ref);
    if (status != noErr) {
        return NO;
    }
    binding.hotKeyRef = ref;

    self.bindings[ownerID] = binding;
    self.bySequence[@(binding.sequence)] = binding;
    return YES;
}

- (void)unregisterOwner:(NSString *)ownerID {
    HotKeyBinding *binding = self.bindings[ownerID];
    if (!binding) { return; }
    if (binding.hotKeyRef) {
        UnregisterEventHotKey(binding.hotKeyRef);
        binding.hotKeyRef = NULL;
    }
    [self.bindings removeObjectForKey:ownerID];
    [self.bySequence removeObjectForKey:@(binding.sequence)];
}

- (void)unregisterItemBindings {
    NSArray<NSString *> *itemOwners = [self.bindings.allKeys
        filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"SELF != %@", HubPanelHotKeyOwner]];
    for (NSString *owner in itemOwners) {
        [self unregisterOwner:owner];
    }
}

- (void)unregisterAll {
    for (HotKeyBinding *binding in self.bindings.allValues) {
        if (binding.hotKeyRef) { UnregisterEventHotKey(binding.hotKeyRef); binding.hotKeyRef = NULL; }
    }
    [self.bindings removeAllObjects];
    [self.bySequence removeAllObjects];
    if (self.handlerRef) {
        RemoveEventHandler(self.handlerRef);
        self.handlerRef = NULL;
    }
}

- (NSString *)ownerOccupyingKeyCode:(UInt32)keyCode modifiers:(UInt32)modifiers {
    for (HotKeyBinding *binding in self.bindings.allValues) {
        if (binding.keyCode == keyCode && binding.modifiers == modifiers) {
            return binding.ownerID;
        }
    }
    return nil;
}

- (void)fireBindingWithSequence:(UInt32)sequence {
    HotKeyBinding *binding = self.bySequence[@(sequence)];
    if (!binding) { return; }
    if (binding.trigger) {
        binding.trigger();
    } else if (self.onTrigger) {
        self.onTrigger();
    }
}

@end
