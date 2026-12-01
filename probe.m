// probe.m —— 只记录，不改任何方法，避免崩溃
#import <Foundation/Foundation.h>
#import <objc/runtime.h>

static NSMutableString *gLog;

static void dumpClass(Class cls) {
    NSString *name = NSStringFromClass(cls);
    if (!name) return;
    BOOL hit = [name rangeOfString:@"License" options:NSCaseInsensitiveSearch].location != NSNotFound ||
               [name rangeOfString:@"Trial" options:NSCaseInsensitiveSearch].location != NSNotFound ||
               [name rangeOfString:@"Gate" options:NSCaseInsensitiveSearch].location != NSNotFound;
    if (!hit) return;

    [gLog appendFormat:@"\n### CLASS %s  (super=%s)\n",
        class_getName(cls),
        class_getSuperclass(cls) ? class_getName(class_getSuperclass(cls)) : "nil"];

    unsigned c = 0;
    Method *ms = class_copyMethodList(cls, &c);
    for (unsigned i = 0; i < c; i++) {
        SEL sel = method_getName(ms[i]);
        char rt[24] = {0};
        method_getReturnType(ms[i], rt, sizeof(rt));
        unsigned nargs = method_getNumberOfArguments(ms[i]);
        [gLog appendFormat:@"  - %-45s ret=%-4s args=%u  types=%s\n",
            sel_getName(sel), rt, nargs - 2, method_getTypeEncoding(ms[i])];
    }
    free(ms);

    // 类方法
    Class meta = object_getClass(cls);
    if (meta) {
        unsigned cc = 0;
        Method *cms = class_copyMethodList(meta, &cc);
        for (unsigned i = 0; i < cc; i++) {
            SEL sel = method_getName(cms[i]);
            char rt[24] = {0};
            method_getReturnType(cms[i], rt, sizeof(rt));
            [gLog appendFormat:@"  + %-45s ret=%-4s types=%s\n",
                sel_getName(sel), rt, method_getTypeEncoding(cms[i])];
        }
        free(cms);
    }
}

static void scan(void) {
    int n = objc_getClassList(NULL, 0);
    if (n <= 0) return;
    Class *cs = (Class *)malloc(sizeof(Class) * n);
    n = objc_getClassList(cs, n);
    for (int i = 0; i < n; i++) dumpClass(cs[i]);
    free(cs);
}

__attribute__((constructor)) static void init(void) {
    @autoreleasepool {
        gLog = [NSMutableString new];
        [gLog appendString:@"# twgate probe\n"];
        scan();
        for (int i = 1; i <= 8; i++) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(i * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{
                [gLog appendFormat:@"\n===== rescan t=%d =====\n", i];
                scan();
                [gLog writeToFile:@"/var/mobile/twgate-probe.log"
                       atomically:YES encoding:NSUTF8StringEncoding error:nil];
            });
        }
        [gLog writeToFile:@"/var/mobile/twgate-probe.log"
               atomically:YES encoding:NSUTF8StringEncoding error:nil];
    }
}
