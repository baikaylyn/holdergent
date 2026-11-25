#import "AppDelegate.h"
#import "HGDiagnostics.h"

int main(int argc, const char *argv[]) {
    if (argc > 1 && strcmp(argv[1], "--selftest") == 0) {
        int failures = HGStoreSelfTest();
        if (argc > 2) {
            NSString *path = [NSString stringWithUTF8String:argv[2]];
            failures += HUBRenderHandleSheet(path);
        }
        return failures == 0 ? 0 : 1;
    }
    if (argc > 1 && strcmp(argv[1], "--render-handle") == 0) {
        NSString *path = (argc > 2) ? [NSString stringWithUTF8String:argv[2]] : nil;
        return HUBRenderHandleSheet(path);
    }
    @autoreleasepool {
        NSString *lockPath = [NSTemporaryDirectory() stringByAppendingPathComponent:@"com.wilkins.holdergent.lock"];
        int lockFD = open(lockPath.fileSystemRepresentation, O_CREAT | O_RDWR, 0644);
        if (lockFD >= 0 && flock(lockFD, LOCK_EX | LOCK_NB) != 0) {
            NSLog(@"HolderGent 已在运行，本次启动退出");
            return 0;
        }

        NSApplication *app = [NSApplication sharedApplication];
        AppDelegate *delegate = [[AppDelegate alloc] init];
        app.delegate = delegate;
        [app setActivationPolicy:NSApplicationActivationPolicyAccessory];
        [app run];
    }
    return 0;
}
