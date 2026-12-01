// twgate3.m —— twoyi 授权门控移除（安全版）
// 关键修正：
//   1. 替身 block 的形参个数必须与目标方法一致，否则栈错位 → SIGABRT
//   2. 不再把「任意返回对象的方法」换成 @"Licensed"，只处理白名单 selector
//   3. BOOL 判定按语义分流：正向词 → YES，负向词 → NO
//   4. 全程记录到 /var/mobile/twgate-v3.log 便于复核

#import <Foundation/Foundation.h>
#import <objc/runtime.h>

static NSMutableString *gLog;
static int gPatched = 0;

static void lg(NSString *fmt, ...) {
    va_list ap; va_start(ap, fmt);
    NSString *s = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    [gLog appendString:s];
    [gLog appendString:@"\n"];
}

// ---------- 替身实现：0 / 1 / 2 个显式参数三种签名 ----------
static BOOL impY0(id s, SEL c) { return YES; }
static BOOL impY1(id s, SEL c, id a) { return YES; }
static BOOL impY2(id s, SEL c, id a, id b) { return YES; }

static BOOL impN0(id s, SEL c) { return NO; }
static BOOL impN1(id s, SEL c, id a) { return NO; }
static BOOL impN2(id s, SEL c, id a, id b) { return NO; }

static long impK0(id s, SEL c) { return 365; }
static long impK1(id s, SEL c, id a) { return 365; }

static id impO0(id s, SEL c) { return @"Licensed"; }

static BOOL containsAny(NSString *hay, NSArray *words) {
    for (NSString *w in words)
        if ([hay rangeOfString:w options:NSCaseInsensitiveSearch].location != NSNotFound) return YES;
    return NO;
}

static void patch(Class cls) {
    NSString *cname = NSStringFromClass(cls);
    if (!cname) return;
    if (!containsAny(cname, @[@"License", @"Trial"])) return;

    unsigned c = 0;
    Method *ms = class_copyMethodList(cls, &c);
    for (unsigned i = 0; i < c; i++) {
        SEL sel = method_getName(ms[i]);
        NSString *s = NSStringFromSelector(sel);
        if (!s.length) continue;

        char rt[24] = {0};
        method_getReturnType(ms[i], rt, sizeof(rt));
        const char *enc = method_getTypeEncoding(ms[i]);
        unsigned nargs = method_getNumberOfArguments(ms[i]);
        unsigned explicit = nargs >= 2 ? nargs - 2 : 0;
        if (explicit > 2) continue;

        BOOL isBool = (rt[0] == 'B' || rt[0] == 'c');
        BOOL isObj  = (rt[0] == '@');
        BOOL isInt  = (rt[0] == 'q' || rt[0] == 'i' || rt[0] == 'Q' || rt[0] == 'I' || rt[0] == 'l');

        // 负向语义：这些返回 NO 才代表「放行」
        NSArray *neg = @[@"blocked", @"locked", @"needed", @"required", @"expired",
                         @"ended", @"denied", @"invalid", @"needsKey", @"needsLicense",
                         @"purchase", @"mustPay", @"outdated", @"versionNotCovered"];
        // 正向语义：这些返回 YES 代表「已授权」
        NSArray *pos = @[@"licensed", @"allowed", @"permitted", @"valid", @"covered",
                         @"admitted", @"active", @"paid", @"unlocked", @"entitled",
                         @"canStart", @"canRun", @"shouldStart", @"shouldProceed",
                         @"isReady", @"granted", @"verified", @"available"];

        if (isBool) {
            BOOL wantYes = containsAny(s, pos);
            BOOL wantNo  = containsAny(s, neg);
            if (!wantYes && !wantNo) continue;

            IMP imp = NULL;
            if (wantNo) {
                imp = explicit == 0 ? (IMP)impN0 : explicit == 1 ? (IMP)impN1 : (IMP)impN2;
            } else {
                imp = explicit == 0 ? (IMP)impY0 : explicit == 1 ? (IMP)impY1 : (IMP)impY2;
            }
            class_replaceMethod(cls, sel, imp, enc);
            lg(@"BOOL  %s -%s → %s (args=%u)", class_getName(cls), sel_getName(sel),
               wantNo ? "NO" : "YES", explicit);
            gPatched++;
            continue;
        }

        if (isInt && explicit == 0 && containsAny(s, @[@"daysLeft", @"days", @"left", @"remaining"])) {
            class_replaceMethod(cls, sel, (IMP)impK0, enc);
            lg(@"INT   %s -%s → 365", class_getName(cls), sel_getName(sel));
            gPatched++;
            continue;
        }

        // 对象返回：仅限明确的状态取值方法，且必须无参
        if (isObj && explicit == 0) {
            NSArray *objWhitelist = @[@"status", @"statusText", @"stateText",
                                      @"statusDescription", @"licenseStatus",
                                      @"receiptStateText", @"badgeText", @"summary"];
            if (containsAny(s, objWhitelist)) {
                class_replaceMethod(cls, sel, (IMP)impO0, enc);
                lg(@"OBJ   %s -%s → @\"Licensed\"", class_getName(cls), sel_getName(sel));
                gPatched++;
            }
        }
    }
    free(ms);
}

static void scan(void) {
    int n = objc_getClassList(NULL, 0);
    if (n <= 0) return;
    Class *cs = (Class *)malloc(sizeof(Class) * n);
    n = objc_getClassList(cs, n);
    for (int i = 0; i < n; i++) patch(cs[i]);
    free(cs);
}

static void flush(void) {
    lg(@"\n# patched=%d", gPatched);
    [gLog writeToFile:@"/var/mobile/twgate-v3.log"
           atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

__attribute__((constructor)) static void init(void) {
    @autoreleasepool {
        gLog = [NSMutableString new];
        lg(@"# twgate v3 start");
        scan();
        flush();
        for (int i = 1; i <= 6; i++) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(i * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{
                lg(@"-- rescan t=%d", i);
                scan();
                flush();
            });
        }
    }
}
