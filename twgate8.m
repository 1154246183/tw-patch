// twgate8.m —— twoyi 授权移除 v8
//
// v7 的教训：只 hook NeoLicense 后，界面从「免费试用已结束」变成
// 「重新激活已保存的授权码」——说明 gate 内部还有一层自己的判定，
// 而且 NeoLicenseGate 有个 block 属性 `unlocked` 才是真正的放行开关。
//
// v8 策略：
//   1. NeoLicense：补全 state / receiptState / updatesUntil 等，全部返回已购态
//   2. NeoLicenseGate：把 `unlocked` 这个 block 换成恒返回 YES 的 block
//      —— 不是 dismiss 界面，而是让它「认为自己已解锁」，从而自己走完启动流程
//
// 依据 twprobe.log 实测方法表：
//   NeoLicenseGate: viewDidLoad, viewDidLayoutSubviews, retry, viewDidAppear:,
//                   update, unlocked(@?), setUnlocked:(v,@?)
//   NeoLicense:     state(q), receiptState(q), updatesUntil(@), allowsStart(B),
//                   runtimeAdmits:(B,@), takeTrialNotice(q), trialDaysLeft(q), summary(@)

#import <Foundation/Foundation.h>
#include <string.h>
#import <objc/runtime.h>

static void logLine(NSString *s) {
    NSString *p = [NSTemporaryDirectory() stringByAppendingPathComponent:@"twgate8.log"];
    NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:p];
    if (!fh) { [s writeToFile:p atomically:YES encoding:NSUTF8StringEncoding error:nil]; return; }
    [fh seekToEndOfFile];
    [fh writeData:[[s stringByAppendingString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding]];
    [fh closeFile];
}

static Class cls(const char *n) { return objc_getClass(n); }

static void hook(Class c, SEL sel, IMP imp) {
    if (!c) return;
    Method m = class_getInstanceMethod(c, sel);
    if (!m) { logLine([NSString stringWithFormat:@"  miss %s", sel_getName(sel)]); return; }
    method_setImplementation(m, imp);
    logLine([NSString stringWithFormat:@"  hook %s", sel_getName(sel)]);
}

// ---------- NeoLicense 返回值 ----------
static BOOL retYES0(id s, SEL c) { return YES; }
static BOOL retYES1(id s, SEL c, id a) { return YES; }
static long ret365(id s, SEL c) { return 365; }
static long ret0(id s, SEL c) { return 0; }
// state / receiptState 用「已购买」枚举，通常是 1 或 2，取 2 覆盖 paid
static long retState2(id s, SEL c) { return 2; }

static id retLicensed(id s, SEL c) {
    static char buf[16] = {0};
    const unsigned char bytes[] = {0xE5,0xB7,0xB2,0xE6,0x8E,0x88,0xE6,0x9D,0x83,0x00};
    memcpy(buf, bytes, sizeof(bytes));
    return [NSString stringWithUTF8String:buf];
}

// updatesUntil / releaseDate 返回远期日期，避免「已过期」
static id retFutureDate(id s, SEL c) {
    static NSDate *d = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        d = [NSDate dateWithTimeIntervalSince1970:2111488000]; // 2036 年
    });
    return d;
}

// ---------- NeoLicenseGate.unlocked 恒真 ----------
// unlocked 是 block 类型属性（ret=@?）。getter 返回一个 block，
// 这个 block 被调用后决定是否放行。替换成永远返回 YES 的 block。
static BOOL (^gYesBlock)(void) = nil;

static id retYesBlock(id s, SEL c) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        gYesBlock = [^BOOL(void) { return YES; } copy];
        logLine(@"  built YES block for unlocked");
    });
    return gYesBlock;
}

// setUnlocked: 收到什么一律忽略，保持我们的 block
static void ignoreSetUnlocked(id s, SEL c, id arg) {
    logLine(@"  setUnlocked: called (ignored, stays YES)");
}

__attribute__((constructor)) static void init(void) {
    @autoreleasepool {
        logLine(@"# twgate8 start");

        Class lic = cls("NeoLicense");
        if (lic) {
            logLine(@"NeoLicense:");
            hook(lic, @selector(allowsStart), (IMP)retYES0);
            hook(lic, NSSelectorFromString(@"runtimeAdmits:"), (IMP)retYES1);
            hook(lic, NSSelectorFromString(@"takeTrialNotice"), (IMP)ret0);
            hook(lic, NSSelectorFromString(@"trialDaysLeft"), (IMP)ret365);
            hook(lic, NSSelectorFromString(@"summary"), (IMP)retLicensed);
            hook(lic, NSSelectorFromString(@"state"), (IMP)retState2);
            hook(lic, NSSelectorFromString(@"receiptState"), (IMP)retState2);
            hook(lic, NSSelectorFromString(@"receiptStateAt:"), (IMP)retYES1);
            hook(lic, NSSelectorFromString(@"updatesUntil"), (IMP)retFutureDate);
            hook(lic, NSSelectorFromString(@"releaseDate"), (IMP)retFutureDate);
            logLine(@"NeoLicense done");
        } else {
            logLine(@"!! NeoLicense not found");
        }

        Class gate = cls("NeoLicenseGate");
        if (gate) {
            logLine(@"NeoLicenseGate:");
            hook(gate, NSSelectorFromString(@"unlocked"), (IMP)retYesBlock);
            hook(gate, NSSelectorFromString(@"setUnlocked:"), (IMP)ignoreSetUnlocked);
            logLine(@"NeoLicenseGate done (unlocked -> YES block)");
        } else {
            logLine(@"!! NeoLicenseGate not found");
        }

        logLine(@"# done");
    }
}
