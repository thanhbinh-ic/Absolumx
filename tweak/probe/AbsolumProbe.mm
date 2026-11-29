// AbsolumProbe.mm — dylib THAM DO cho Absolum 1.0.144 (iOS, Mono Full-AOT).
// Khong sua game, khong dong den save. Hien nut noi (keo duoc) -> mo menu, thu:
//  * thong tin may / ban game / UUID + segment cua binary Absolum, slide ASLR
//  * co ghi/sua duoc ma khong (csops: CS_DEBUGGED / get-task-allow, JIT?)
//  * dlsym cac ham mono_* / xamarin_*
//  * QUET BO NHO tim cau truc MonoAotFileInfo (da duoc dyld rebase, nen doc duoc
//    dia chi that) de lay bang dia chi ham AOT -> viet hook chinh xac o buoc sau
//  * nut "Thu ghi ma" (ghi lai CHINH 4 byte cu vao __text) de biet may co cho sua ma khong
// Ket qua luu: Documents/AbsolumMod/AbsolumProbe.txt, co nut Sao chep / Chia se.
#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import <mach/mach.h>
#import <mach/vm_map.h>
#import <libkern/OSCacheControl.h>
#import <sys/utsname.h>
#import <dlfcn.h>
#include <string.h>
#include <stdint.h>
#include <vector>

extern "C" int csops(pid_t pid, unsigned int ops, void* useraddr, size_t usersize);

#define CS_GET_TASK_ALLOW 0x00000004
#define CS_HARD           0x00000100
#define CS_KILL           0x00000200
#define CS_RESTRICT       0x00000800
#define CS_DEBUGGED       0x10000000

// ----------------------------------------------------------------------------
// Image chinh (index 0 = executable Absolum)
// ----------------------------------------------------------------------------
struct SecInfo { char seg[17]; char name[17]; uintptr_t addr; uint64_t size; };
static const struct mach_header_64* gMH = NULL;
static uintptr_t gBase = 0, gEnd = 0;
static std::vector<SecInfo>* gSecs = NULL;
static uintptr_t gTextSec = 0;

static void LoadImageInfo(NSMutableString* R) {
    gMH = (const struct mach_header_64*)_dyld_get_image_header(0);
    intptr_t slide = _dyld_get_image_vmaddr_slide(0);
    if (!gMH) { [R appendString:@"!! khong lay duoc header image 0\n"]; return; }
    gBase = (uintptr_t)gMH; gEnd = gBase;
    if (!gSecs) gSecs = new std::vector<SecInfo>();
    gSecs->clear();
    const uint8_t* p = (const uint8_t*)(gMH + 1);
    unsigned char uuid[16] = {0}; BOOL hasUUID = NO;
    [R appendFormat:@"image0: %s\n", _dyld_get_image_name(0)];
    [R appendFormat:@"header=0x%lx slide=0x%lx\n", (unsigned long)gBase, (unsigned long)slide];
    for (uint32_t i = 0; i < gMH->ncmds; i++) {
        const struct load_command* lc = (const struct load_command*)p;
        if (lc->cmd == LC_SEGMENT_64) {
            const struct segment_command_64* sg = (const struct segment_command_64*)p;
            char sn[17] = {0}; memcpy(sn, sg->segname, 16);
            uintptr_t a = (uintptr_t)(sg->vmaddr + slide);
            if (strcmp(sn, "__PAGEZERO") != 0 && a + sg->vmsize > gEnd) gEnd = a + sg->vmsize;
            [R appendFormat:@"  seg %-14s vm=0x%lx size=0x%llx prot=%d/%d\n", sn,
                (unsigned long)a, (unsigned long long)sg->vmsize, sg->initprot, sg->maxprot];
            const struct section_64* sc = (const struct section_64*)(sg + 1);
            for (uint32_t j = 0; j < sg->nsects; j++) {
                SecInfo si; memset(&si, 0, sizeof si);
                memcpy(si.seg, sc[j].segname, 16); memcpy(si.name, sc[j].sectname, 16);
                si.addr = (uintptr_t)(sc[j].addr + slide); si.size = sc[j].size;
                gSecs->push_back(si);
                if (!strcmp(si.seg, "__TEXT") && !strcmp(si.name, "__text") && !gTextSec) gTextSec = si.addr;
            }
        } else if (lc->cmd == LC_UUID) {
            memcpy(uuid, ((const struct uuid_command*)p)->uuid, 16); hasUUID = YES;
        }
        p += lc->cmdsize;
    }
    if (hasUUID) {
        NSUUID* u = [[NSUUID alloc] initWithUUIDBytes:uuid];
        [R appendFormat:@"UUID=%@  (ban dump trong repo: 58F329BF-2E61-4E01-BD42-76BFE426685D)\n", u.UUIDString];
    }
}

// ----------------------------------------------------------------------------
// Quet MonoAotFileInfo trong bo nho
// ----------------------------------------------------------------------------
static inline BOOL InImg(uint64_t v) { return v >= gBase && v < gEnd; }

static void ScanAotInfo(NSMutableString* R) {
    if (!gSecs) return;
    int found = 0, printed = 0;
    [R appendString:@"\n== Quet MonoAotFileInfo (ver 100..260, dummy=0, >=8/12 con tro trong image) ==\n"];
    for (auto& s : *gSecs) {
        BOOL ok = (!strcmp(s.name, "__const") || !strcmp(s.seg, "__DATA") || !strcmp(s.seg, "__DATA_CONST")
                   || !strcmp(s.seg, "__DATA_DIRTY"));
        if (!ok || s.size < 128) continue;
        const uint8_t* b = (const uint8_t*)s.addr;
        for (uint64_t o = 0; o + 128 <= s.size; o += 8) {
            uint32_t ver = *(const uint32_t*)(b + o), dum = *(const uint32_t*)(b + o + 4);
            if (dum != 0 || ver < 100 || ver > 260) continue;
            const uint64_t* q = (const uint64_t*)(b + o + 8);
            int c = 0; for (int k = 0; k < 12; k++) if (q[k] && InImg(q[k])) c++;
            if (c < 8) continue;
            found++;
            if (printed >= 40) continue;
            printed++;
            [R appendFormat:@"@img+0x%lx (%s,%s) ver=%u :", (unsigned long)(s.addr + o - gBase), s.seg, s.name, ver];
            for (int k = 0; k < 40 && o + 8 + (k + 1) * 8 <= s.size; k++) {
                uint64_t v = q[k];
                if (InImg(v)) [R appendFormat:@" +%llx", (unsigned long long)(v - gBase)];
                else [R appendFormat:@" %llx", (unsigned long long)v];
            }
            [R appendString:@"\n"];
        }
    }
    [R appendFormat:@"-> %d ung vien (in toi da 40)\n", found];
}

// ----------------------------------------------------------------------------
// Bao cao
// ----------------------------------------------------------------------------
static NSString* ReportPath(void) {
    NSString* docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    NSString* dir = [docs stringByAppendingPathComponent:@"AbsolumMod"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    return [dir stringByAppendingPathComponent:@"AbsolumProbe.txt"];
}

static NSString* BuildReport(void) {
    NSMutableString* R = [NSMutableString string];
    NSDictionary* inf = NSBundle.mainBundle.infoDictionary;
    struct utsname u; uname(&u);
    [R appendFormat:@"AbsolumProbe v1 | %@ %@ (%@) | %s | iOS %@\n",
        inf[@"CFBundleIdentifier"], inf[@"CFBundleShortVersionString"], inf[@"CFBundleVersion"],
        u.machine, UIDevice.currentDevice.systemVersion];
    LoadImageInfo(R);

    uint32_t fl = 0; int rc = csops(getpid(), 0, &fl, sizeof fl);
    [R appendFormat:@"\ncsops rc=%d flags=0x%08x  get-task-allow=%d debugged(JIT)=%d hard=%d kill=%d restrict=%d\n",
        rc, fl, !!(fl & CS_GET_TASK_ALLOW), !!(fl & CS_DEBUGGED), !!(fl & CS_HARD), !!(fl & CS_KILL), !!(fl & CS_RESTRICT)];

    [R appendString:@"\n== dlsym ==\n"];
    const char* names[] = {"mono_get_root_domain", "mono_domain_get", "mono_thread_attach", "mono_runtime_invoke",
        "mono_class_from_name", "mono_assembly_open", "mono_aot_register_module", "mono_jit_init",
        "xamarin_UIApplicationMain", "MSHookFunction", "DobbyHook", "substitute_hook_functions"};
    for (auto n : names) [R appendFormat:@"%-28s %@\n", n, dlsym(RTLD_DEFAULT, n) ? @"CO" : @"khong"];

    [R appendString:@"\n== file trong bundle ==\n"];
    NSFileManager* fm = NSFileManager.defaultManager;
    for (NSString* f in @[@"Absolum.aotdata.arm64", @"aot-instances.aotdata.arm64", @"Absolum.dll", @"mscorlib.aotdata.arm64"]) {
        NSString* p = [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:f];
        NSDictionary* a = [fm attributesOfItemAtPath:p error:nil];
        [R appendFormat:@"%@ : %@\n", f, a ? [NSString stringWithFormat:@"%llu byte", [a fileSize]] : @"KHONG THAY"];
    }

    [R appendString:@"\n== image nap (rut gon) ==\n"];
    uint32_t n = _dyld_image_count();
    for (uint32_t i = 0; i < n && i < 40; i++) {
        const char* nm = _dyld_get_image_name(i); const char* sl = strrchr(nm, '/');
        if (strstr(nm, "/System/") || strstr(nm, "/usr/lib/")) continue;
        [R appendFormat:@"[%u] %s 0x%lx\n", i, sl ? sl + 1 : nm, (unsigned long)_dyld_get_image_header(i)];
    }

    ScanAotInfo(R);
    [R appendString:@"\n-- het --\n"];
    [R writeToFile:ReportPath() atomically:YES encoding:NSUTF8StringEncoding error:nil];
    NSLog(@"[AbsolumProbe] da ghi %@", ReportPath());
    return R;
}

// Ghi lai CHINH 4 byte cu o dau __text. Neu may khong cho sua ma thi vm_protect that bai
// (an toan) hoac -- hiem -- game bi kill. Chi chay khi nguoi dung bam nut.
static NSString* CodeWriteTest(void) {
    if (!gTextSec) return @"chua co dia chi __text (bam Quet lai truoc)";
    uintptr_t addr = gTextSec + 0x100;
    vm_address_t page = addr & ~((uintptr_t)vm_page_size - 1);
    kern_return_t k1 = vm_protect(mach_task_self(), page, vm_page_size, FALSE,
                                  VM_PROT_READ | VM_PROT_WRITE | VM_PROT_COPY);
    if (k1 != KERN_SUCCESS) return [NSString stringWithFormat:@"vm_protect RW that bai kr=%d -> KHONG sua duoc ma (can JIT/TrollStore)", k1];
    volatile uint32_t* w = (volatile uint32_t*)addr; uint32_t v = *w; *w = v;
    kern_return_t k2 = vm_protect(mach_task_self(), page, vm_page_size, FALSE, VM_PROT_READ | VM_PROT_EXECUTE);
    sys_icache_invalidate((void*)addr, 4);
    return [NSString stringWithFormat:@"GHI MA OK: RW kr=%d, tra RX kr=%d (identity write tai 0x%lx)", k1, k2, (unsigned long)addr];
}

// ----------------------------------------------------------------------------
// UI: nut noi + panel
// ----------------------------------------------------------------------------
@interface AMWindow : UIWindow @end
@implementation AMWindow
- (UIView*)hitTest:(CGPoint)p withEvent:(UIEvent*)e {
    UIView* v = [super hitTest:p withEvent:e];
    return (v == self || v == self.rootViewController.view) ? nil : v;
}
@end

@interface AMVC : UIViewController
@property (nonatomic, strong) UIButton* fab;
@property (nonatomic, strong) UIView* panel;
@property (nonatomic, strong) UITextView* text;
@property (nonatomic, copy) NSString* report;
@end

@implementation AMVC
- (void)loadView { UIView* v = [UIView new]; v.backgroundColor = UIColor.clearColor; self.view = v; }
- (UIButton*)btn:(NSString*)t action:(SEL)a {
    UIButton* b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setTitle:t forState:UIControlStateNormal]; b.titleLabel.font = [UIFont boldSystemFontOfSize:13];
    b.backgroundColor = [UIColor colorWithWhite:0.2 alpha:1]; b.layer.cornerRadius = 6;
    [b setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    [b addTarget:self action:a forControlEvents:UIControlEventTouchUpInside];
    return b;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.fab = [UIButton buttonWithType:UIButtonTypeSystem];
    self.fab.frame = CGRectMake(20, 120, 48, 48);
    self.fab.backgroundColor = [UIColor colorWithRed:0.6 green:0.1 blue:0.1 alpha:0.9];
    self.fab.layer.cornerRadius = 24;
    [self.fab setTitle:@"⚔️" forState:UIControlStateNormal];
    self.fab.titleLabel.font = [UIFont systemFontOfSize:24];
    [self.fab addTarget:self action:@selector(toggle) forControlEvents:UIControlEventTouchUpInside];
    [self.fab addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(drag:)]];
    [self.view addSubview:self.fab];

    self.panel = [UIView new];
    self.panel.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.96];
    self.panel.layer.cornerRadius = 10; self.panel.hidden = YES;
    self.panel.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:self.panel];

    self.text = [UITextView new];
    self.text.editable = NO; self.text.backgroundColor = UIColor.clearColor;
    self.text.textColor = [UIColor colorWithRed:0.7 green:1 blue:0.7 alpha:1];
    self.text.font = [UIFont fontWithName:@"Menlo" size:9];
    [self.panel addSubview:self.text];

    NSArray* items = @[ @[@"Quet lai", @"rescan"], @[@"Sao chep", @"copyReport"], @[@"Chia se", @"shareReport"],
                        @[@"Thu ghi ma", @"codetest"], @[@"Dong", @"toggle"] ];
    for (NSUInteger i = 0; i < items.count; i++) {
        UIButton* b = [self btn:items[i][0] action:NSSelectorFromString(items[i][1])];
        b.tag = 100 + (NSInteger)i; [self.panel addSubview:b];
    }
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect bnd = self.view.bounds; UIEdgeInsets si = self.view.safeAreaInsets;
    self.panel.frame = CGRectMake(si.left + 8, si.top + 60, bnd.size.width - si.left - si.right - 16,
                                  bnd.size.height - si.top - si.bottom - 70);
    CGFloat w = self.panel.bounds.size.width, h = self.panel.bounds.size.height, bw = (w - 6 * 6) / 5.0;
    for (int i = 0; i < 5; i++) [self.panel viewWithTag:100 + i].frame = CGRectMake(6 + i * (bw + 6), 6, bw, 32);
    self.text.frame = CGRectMake(6, 44, w - 12, h - 50);
}
- (void)drag:(UIPanGestureRecognizer*)g {
    CGPoint t = [g translationInView:self.view];
    self.fab.center = CGPointMake(self.fab.center.x + t.x, self.fab.center.y + t.y);
    [g setTranslation:CGPointMake(0, 0) inView:self.view];
}
- (void)toggle {
    self.panel.hidden = !self.panel.hidden;
    if (!self.panel.hidden && !self.report) [self rescan];
}
- (void)rescan {
    self.text.text = @"dang quet...";
    dispatch_async(dispatch_get_main_queue(), ^{
        self.report = BuildReport(); self.text.text = self.report; });
}
- (void)copyReport { if (self.report) UIPasteboard.generalPasteboard.string = self.report; }
- (void)shareReport {
    if (!self.report) return;
    UIActivityViewController* a = [[UIActivityViewController alloc]
        initWithActivityItems:@[[NSURL fileURLWithPath:ReportPath()]] applicationActivities:nil];
    a.popoverPresentationController.sourceView = self.panel;
    a.popoverPresentationController.sourceRect = CGRectMake(self.panel.bounds.size.width / 2, 40, 1, 1);
    [self presentViewController:a animated:YES completion:nil];
}
- (void)codetest {
    NSString* r = CodeWriteTest();
    self.report = [(self.report ?: @"") stringByAppendingFormat:@"\n== THU GHI MA ==\n%@\n", r];
    [self.report writeToFile:ReportPath() atomically:YES encoding:NSUTF8StringEncoding error:nil];
    self.text.text = self.report;
}
@end

static AMWindow* gWin = nil;

static void ShowUI(void) {
    if (gWin) return;
    AMWindow* w = nil;
    if (@available(iOS 13.0, *)) {
        for (UIScene* sc in UIApplication.sharedApplication.connectedScenes)
            if ([sc isKindOfClass:UIWindowScene.class] && sc.activationState == UISceneActivationStateForegroundActive) {
                w = [[AMWindow alloc] initWithWindowScene:(UIWindowScene*)sc]; break; }
    }
    if (!w) w = [[AMWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    w.windowLevel = UIWindowLevelAlert + 1;
    w.rootViewController = [AMVC new];
    w.backgroundColor = UIColor.clearColor;
    w.hidden = NO;
    gWin = w;
}

__attribute__((constructor)) static void AbsolumProbeInit(void) {
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil
        queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification*) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ ShowUI(); });
        }];
}
