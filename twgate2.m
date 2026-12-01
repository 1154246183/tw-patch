// twgate.m —— twoyi 授权门控移除（运行时 hook 版）
#import <Foundation/Foundation.h>
#import <objc/runtime.h>

static BOOL tw_yes(id self, SEL _cmd) { return YES; }
static BOOL tw_no(id self, SEL _cmd) { return NO; }
static void tw_nop(id self, SEL _cmd) { }
static id tw_lit(id self, SEL _cmd) { return @"Licensed"; }
static long tw_365(id self, SEL _cmd) { return 365; }

static BOOL looksLicense(NSString *n) {
    if (!n) return NO;
    return [n rangeOfString:@"License" options:NSCaseInsensitiveSearch].location != NSNotFound ||
           [n rangeOfString:@"Trial"   options:NSCaseInsensitiveSearch].location != NSNotFound;
}

static void patchClass(Class cls) {
    NSString *name = NSStringFromClass(cls);
    if (!looksLicense(name)) return;

    unsigned c = 0;
    Method *ms = class_copyMethodList(cls, &c);
    for (unsigned i = 0; i < c; i++) {
        SEL sel = method_getName(ms[i]);
        NSString *s = NSStringFromSelector(sel);
        if (!s) continue;
        char rt[16] = {0};
        method_getReturnType(ms[i], rt, sizeof(rt));
        const char *enc = method_getTypeEncoding(ms[i]);

        // 参数个数 > 0 的（回调式）必须保原样，否则 block 签名不匹配
        unsigned nargs = method_getNumberOfArguments(ms[i]);
        if (nargs > 3) continue;

        BOOL b = (rt[0]=='B' || rt[0]=='c');
        BOOL o = (rt[0]=='@');
        BOOL v = (rt[0]=='v');
        BOOL q = (rt[0]=='q' || rt[0]=='i' || rt[0]=='Q' || rt[0]=='I' || rt[0]=='l');

        if (b) {
            class_replaceMethod(cls, sel, (IMP)tw_yes, enc);
        } else if (o) {
            class_replaceMethod(cls, sel, (IMP)tw_lit, enc);
        } else if (q) {
            class_replaceMethod(cls, sel, (IMP)tw_365, enc);
        } else if (v && s.length) {
            class_replaceMethod(cls, sel, (IMP)tw_nop, enc);
        }
    }
    free(ms);
}

static void scan(void) {
    int n = objc_getClassList(NULL, 0);
    if (n <= 0) return;
    Class *cs = (Class *)malloc(sizeof(Class) * n);
    n = objc_getClassList(cs, n);
    for (int i = 0; i < n; i++) patchClass(cs[i]);
    free(cs);
}

__attribute__((constructor)) static void init(void) {
    @autoreleasepool {
        scan();
        for (int i = 1; i <= 6; i++) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(i * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{ scan(); });
        }
    }
}
