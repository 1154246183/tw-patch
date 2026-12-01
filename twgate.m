// twgate.m —— twoyi 授权门控移除注入库
// 目标：让 NeoLicenseGate / NeoLicenseController 永远处于「已授权」状态
// 编译：clang -arch arm64e -arch arm64 -dynamiclib -framework Foundation -framework Security -framework UIKit -o twgate.dylib twgate.m -lsubstrate

#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <UIKit/UIKit.h>

typedef void (*VoidBlock)(id);

static void swizzleMethod(Class cls, SEL orig, SEL repl) {
    if (!cls) return;
    Method m1 = class_getInstanceMethod(cls, orig);
    Method m2 = class_getInstanceMethod(cls, repl);
    if (m1 && m2) {
        method_exchangeImplementations(m1, m2);
    }
}

// ---- 工具：把任意方法变成「返回 YES / 返回 0 / 空操作」 ----

static void stubReturns(Class cls, SEL sel, id retVal, BOOL isBool, BOOL isInt) {
    if (!cls) return;
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return;
    IMP old = method_getImplementation(m);
    IMP newImp = imp_implementationWithBlock(^id(id self_, ...) {
        return retVal;
    });
    (void)old;
    class_replaceMethod(cls, sel, newImp, method_getTypeEncoding(m));
}

// ---- 1. 主入口：NeoLicenseGate ----

static BOOL tw_canStart(id self_) { return YES; }
static BOOL tw_licensed(id self_) { return YES; }
static BOOL tw_needsKey(id self_) { return NO; }
static BOOL tw_isTrial(id self_) { return NO; }
static BOOL tw_trialEnded(id self_) { return NO; }
static NSInteger tw_daysLeft(id self_) { return 365; }
static id tw_statusString(id self_) { return @"Licensed"; }
static void tw_allow(id self_) {}

// NeoLicenseGate 对象本身长期存活，这里给一个全局单例兜底
static id tw_gateSingleton(void) { return nil; }

// ---- 2. 拦截所有 .license / .trial 类 ----

static void patchClassIfLicenseRelated(Class cls) {
    NSString *name = NSStringFromClass(cls);
    if (!name) return;
    BOOL looksLicense = [name rangeOfString:@"License" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                        [name rangeOfString:@"Trial" options:NSCaseInsensitiveSearch].location != NSNotFound;
    if (!looksLicense) return;

    // 枚举该类的所有方法，把「看起来像布尔判定」的方法统统返回 YES
    unsigned int count = 0;
    Method *methods = class_copyMethodList(cls, &count);
    for (unsigned int i = 0; i < count; i++) {
        SEL sel = method_getName(methods[i]);
        NSString *selName = NSStringFromSelector(sel);
        if (!selName) continue;

        char retType[16] = {0};
        method_getReturnType(methods[i], retType, sizeof(retType));

        BOOL retBool = (retType[0] == 'B' || retType[0] == 'c');
        BOOL retObj  = (retType[0] == '@');
        BOOL retVoid = (retType[0] == 'v');
        BOOL retInt  = (retType[0] == 'i' || retType[0] == 'q' || retType[0] == 'Q' || retType[0] == 'I');

        // 判定类方法：名字含 should/can/is/needs/has/allow/valid/enabled/covered/block
        NSArray *boolWords = @[@"should", @"can", @"is", @"needs", @"has", @"allow",
                               @"valid", @"enabled", @"covered", @"block", @"pass",
                               @"gate", @"proceed", @"ok", @"expired", @"ended"];
        BOOL nameLooksBool = NO;
        for (NSString *w in boolWords) {
            if ([selName rangeOfString:w options:NSCaseInsensitiveSearch].location != NSNotFound) {
                nameLooksBool = YES; break;
            }
        }

        if (retBool && nameLooksBool) {
            IMP imp = imp_implementationWithBlock(^BOOL(id s) { return YES; });
            class_replaceMethod(cls, sel, imp, method_getTypeEncoding(methods[i]));
        } else if (retObj && (nameLooksBool || [selName rangeOfString:@"status" options:NSCaseInsensitiveSearch].location != NSNotFound)) {
            IMP imp = imp_implementationWithBlock(^id(id s) { return @"Licensed"; });
            class_replaceMethod(cls, sel, imp, method_getTypeEncoding(methods[i]));
        } else if (retInt && [selName rangeOfString:@"left" options:NSCaseInsensitiveSearch].location != NSNotFound) {
            IMP imp = imp_implementationWithBlock(^long(id s) { return 365L; });
            class_replaceMethod(cls, sel, imp, method_getTypeEncoding(methods[i]));
        } else if (retVoid && nameLooksBool) {
            IMP imp = imp_implementationWithBlock(^(id s) { });
            class_replaceMethod(cls, sel, imp, method_getTypeEncoding(methods[i]));
        }
    }
    free(methods);
}

// ---- 3. 启动时扫描 + 动态类钩子 ----

static void twScanAll(Class *classes, unsigned int count) {
    for (unsigned int i = 0; i < count; i++) {
        patchClassIfLicenseRelated(classes[i]);
    }
}

__attribute__((constructor))
static void twInit(void) {
    @autoreleasepool {
        int numClasses = objc_getClassList(NULL, 0);
        if (numClasses > 0) {
            Class *classes = (Class *)malloc(sizeof(Class) * numClasses);
            numClasses = objc_getClassList(classes, numClasses);
            twScanAll(classes, numClasses);
            free(classes);
        }

        // 周期性补扫，覆盖延迟加载的类
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            int n = objc_getClassList(NULL, 0);
            if (n > 0) {
                Class *cs = (Class *)malloc(sizeof(Class) * n);
                n = objc_getClassList(cs, n);
                twScanAll(cs, n);
                free(cs);
            }
        });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            int n = objc_getClassList(NULL, 0);
            if (n > 0) {
                Class *cs = (Class *)malloc(sizeof(Class) * n);
                n = objc_getClassList(cs, n);
                twScanAll(cs, n);
                free(cs);
            }
        });
    }
}
