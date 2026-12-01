// twgate4.m —— twoyi 授权门控移除（按真实 selector 精确 hook）
// 依据 probe2 实测名单：
//   NeoLicense : allowsStart(B,0) runtimeAdmits:(B,1) takeTrialNotice(q,0)
//                trialDaysLeft(q,0) summary(@,0) state(q,0) receiptState(q,0)
//   NeoLicenseGate : UIViewController   ← 试用弹窗本身就是这个 VC
// 策略：放行判定 + 兜底关掉 gate 画面

#import <Foundation/Foundation.h>
#include <string.h>
#import <objc/runtime.h>
#import <UIKit/UIKit.h>

static void logLine(NSString *s) {
    NSString *p = [NSTemporaryDirectory() stringByAppendingPathComponent:@"twgate4.log"];
    NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:p];
    if (!fh) { [s writeToFile:p atomically:YES encoding:NSUTF8StringEncoding error:nil]; return; }
    [fh seekToEndOfFile];
    [fh writeData:[[s stringByAppendingString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding]];
    [fh closeFile];
}

static Class cls(const char *n) { return objc_getClass(n); }

static void hook(Class c, SEL sel, IMP imp, const char **origOut) {
    if (!c) return;
    Method m = class_getInstanceMethod(c, sel);
    if (!m) return;
    if (origOut) *origOut = method_setImplementation(m, imp);
    else method_setImplementation(m, imp);
}

// ---------- 替身 ----------
static BOOL retYES0(id s, SEL c) { return YES; }
static BOOL retYES1(id s, SEL c, id a) { return YES; }
static long ret365(id s, SEL c) { return 365; }
static long ret0(id s, SEL c) { return 0; }
static id retLicensed(id s, SEL c) {
    static char buf[16] = {0};
    const unsigned char bytes[] = {0xE5,0xB7,0xB2,0xE6,0x8E,0x88,0xE6,0x9D,0x83,0x00};
    memcpy(buf, bytes, sizeof(bytes));
    return [NSString stringWithUTF8String:buf];
}

// ---------- gate 自动关闭 ----------
static IMP gOrigViewDidAppear = NULL;
static IMP gOrigViewDidLoad = NULL;

static void gateAppear(id self, SEL _cmd, BOOL animated) {
    if (gOrigViewDidAppear)
        ((void (*)(id, SEL, BOOL))gOrigViewDidAppear)(self, _cmd, animated);

    logLine(@"gate viewDidAppear");
    __weak id weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.03 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        UIViewController *vc = (UIViewController *)weakSelf;
        if (!vc) return;
        UIViewController *p = vc.presentingViewController;
        if (p) {
            logLine(@"gate dismiss via presentingVC");
            [p dismissViewControllerAnimated:NO completion:nil];
        } else if (vc.navigationController) {
            logLine(@"gate pop nav");
            [vc.navigationController popViewControllerAnimated:NO];
        } else {
            logLine(@"gate hide view");
            vc.view.hidden = YES;
            vc.view.userInteractionEnabled = NO;
        }
    });
}

static void gateDidLoad(id self, SEL _cmd) {
    if (gOrigViewDidLoad) ((void (*)(id, SEL))gOrigViewDidLoad)(self, _cmd);
    logLine(@"gate viewDidLoad");
}

__attribute__((constructor)) static void init(void) {
    @autoreleasepool {
        logLine(@"# twgate6 ZH start");

        Class lic = cls("NeoLicense");
        if (lic) {
            hook(lic, @selector(allowsStart), (IMP)retYES0, NULL);
            hook(lic, NSSelectorFromString(@"runtimeAdmits:"), (IMP)retYES1, NULL);
            hook(lic, NSSelectorFromString(@"takeTrialNotice"), (IMP)ret0, NULL);
            hook(lic, NSSelectorFromString(@"trialDaysLeft"), (IMP)ret365, NULL);
            hook(lic, NSSelectorFromString(@"summary"), (IMP)retLicensed, NULL);
            logLine(@"hooked NeoLicense");
        } else logLine(@"!! NeoLicense not found");

        Class gate = cls("NeoLicenseGate");
        if (gate) {
            hook(gate, NSSelectorFromString(@"viewDidAppear:"), (IMP)gateAppear, (const char **)&gOrigViewDidAppear);
            hook(gate, NSSelectorFromString(@"viewDidLoad"), (IMP)gateDidLoad, (const char **)&gOrigViewDidLoad);
            logLine(@"hooked NeoLicenseGate");
        } else logLine(@"!! NeoLicenseGate not found");

        logLine(@"# done");
    }
}
