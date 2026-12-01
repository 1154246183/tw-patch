// probe2.m —— 只探测不改，日志写进 App 沙盒（一定有权限）
#import <Foundation/Foundation.h>
#import <objc/runtime.h>

static NSString *logPath(void) {
    return [NSTemporaryDirectory() stringByAppendingPathComponent:@"twprobe.log"];
}

static void append(NSString *s) {
    NSString *p = logPath();
    NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:p];
    if (!fh) {
        [s writeToFile:p atomically:YES encoding:NSUTF8StringEncoding error:nil];
        return;
    }
    [fh seekToEndOfFile];
    [fh writeData:[s dataUsingEncoding:NSUTF8StringEncoding]];
    [fh closeFile];
}

static BOOL related(NSString *n) {
    if (!n) return NO;
    return [n rangeOfString:@"License" options:NSCaseInsensitiveSearch].location != NSNotFound ||
           [n rangeOfString:@"Trial" options:NSCaseInsensitiveSearch].location != NSNotFound ||
           [n rangeOfString:@"Paywall" options:NSCaseInsensitiveSearch].location != NSNotFound ||
           [n rangeOfString:@"Purchase" options:NSCaseInsensitiveSearch].location != NSNotFound;
}

static void dumpOne(Class cls) {
    NSString *cn = NSStringFromClass(cls);
    if (!related(cn)) return;

    NSMutableString *o = [NSMutableString string];
    Class sup = class_getSuperclass(cls);
    [o appendFormat:@"\n### %s  super=%s\n", class_getName(cls),
        sup ? class_getName(sup) : "nil"];

    unsigned c = 0;
    Method *ms = class_copyMethodList(cls, &c);
    for (unsigned i = 0; i < c; i++) {
        SEL sel = method_getName(ms[i]);
        char rt[24] = {0};
        method_getReturnType(ms[i], rt, sizeof(rt));
        unsigned na = method_getNumberOfArguments(ms[i]);
        char *enc = method_copyReturnType(ms[i]);
        [o appendFormat:@"  - %-40s ret=%s args=%u\n",
            sel_getName(sel), enc ? enc : "?", na >= 2 ? na - 2 : 0];
        free(enc);
    }
    free(ms);

    Class meta = object_getClass(cls);
    unsigned cc = 0;
    Method *cms = class_copyMethodList(meta, &cc);
    for (unsigned i = 0; i < cc; i++) {
        [o appendFormat:@"  + %-40s\n", sel_getName(method_getName(cms[i]))];
    }
    free(cms);
    append(o);
}

static void scan(void) {
    int n = objc_getClassList(NULL, 0);
    if (n <= 0) return;
    Class *cs = (Class *)malloc(sizeof(Class) * n);
    n = objc_getClassList(cs, n);
    for (int i = 0; i < n; i++) dumpOne(cs[i]);
    free(cs);
}

__attribute__((constructor)) static void init(void) {
    @autoreleasepool {
        append([NSString stringWithFormat:@"# probe2 start tmp=%@\n", NSTemporaryDirectory()]);
        scan();
        append(@"# scan done\n");
        for (int i = 1; i <= 10; i++) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(i * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{
                append([NSString stringWithFormat:@"\n===== rescan t=%d =====\n", i]);
                scan();
            });
        }
    }
}
