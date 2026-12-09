// twgate7.m —— twoyi 授权移除 v7（方案 A：只放行判定，不碰 UI）
//
// 与 v6 的关键差异：
//   v6 hook 了 NeoLicenseGate 的 viewDidAppear:/viewDidLoad 并强行 dismiss，
//   导致两仪的启动链路在弹窗处被切断，Android 永远起不来（实测 android_booted=false）。
//
//   v7 只替换 NeoLicense 的授权判定方法，让 gate 自己走完原本的流程：
//   判定返回 YES → gate 内部逻辑自然放行 → 启动 Android。
//   完全不 hook 任何 UIViewController 方法。
//
// 实测依据（12-06 21:35 日志）：
//   sys.boot_completed=1 是在原版授权下正常到达的，
//   dylib 介入 UI 之后启动链路才断。

#import <Foundation/Foundation.h>
#include <string.h>
#import <objc/runtime.h>

static void logLine(NSString *s) {
    NSString *p = [NSTemporaryDirectory() stringByAppendingPathComponent:@"twgate7.log"];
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
    if (!m) { logLine([NSString stringWithFormat:@"miss %s", sel_getName(sel)]); return; }
    if (origOut) *origOut = method_setImplementation(m, imp);
    else method_setImplementation(m, imp);
    logLine([NSString stringWithFormat:@"hook %s", sel_getName(sel)]);
}

// ---------- 仅替换授权判定 ----------
static BOOL retYES0(id s, SEL c) { return YES; }
static BOOL retYES1(id s, SEL c, id a) { return YES; }
static long ret365(id s, SEL c) { return 365; }
static long ret0(id s, SEL c) { return 0; }

static id retLicensed(id s, SEL c) {
    // 用字节数组，避免源码到编译阶段的编码丢失
    static char buf[16] = {0};
    const unsigned char bytes[] = {0xE5,0xB7,0xB2,0xE6,0x8E,0x88,0xE6,0x9D,0x83,0x00};
    memcpy(buf, bytes, sizeof(bytes));
    return [NSString stringWithUTF8String:buf];
}

__attribute__((constructor)) static void init(void) {
    @autoreleasepool {
        logLine(@"# twgate7 start (license-only, no UI hook)");

        Class lic = cls("NeoLicense");
        if (lic) {
            hook(lic, @selector(allowsStart), (IMP)retYES0, NULL);
            hook(lic, NSSelectorFromString(@"runtimeAdmits:"), (IMP)retYES1, NULL);
            hook(lic, NSSelectorFromString(@"takeTrialNotice"), (IMP)ret0, NULL);
            hook(lic, NSSelectorFromString(@"trialDaysLeft"), (IMP)ret365, NULL);
            hook(lic, NSSelectorFromString(@"summary"), (IMP)retLicensed, NULL);
            logLine(@"hooked NeoLicense (5 selectors)");
        } else {
            logLine(@"!! NeoLicense not found");
        }

        // 显式不碰 NeoLicenseGate —— 让它自己完成启动流程
        Class gate = cls("NeoLicenseGate");
        logLine(gate ? @"NeoLicenseGate present, intentionally NOT hooked"
                     : @"NeoLicenseGate absent");

        logLine(@"# done");
    }
}
