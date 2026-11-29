// AbsolumMem.mm — menu quét/ghi/khóa bộ nhớ (kiểu GameGuardian) cho Absolum, tiêm bằng dylib.
// KHÔNG sửa mã, KHÔNG đụng save: chỉ đọc/ghi vùng nhớ dữ liệu (RW) của chính game,
// nên chạy được trên máy không JIT (csops: kill=1, debugged=0).
//  * Kiểu INT : số nguyên 32-bit (vd hubGold = tiền hub).
//  * Kiểu FIX : game lưu số thực dạng Fix = int32 raw, giá trị = raw / 65536 (Life, Mana, Gold trong run...).
//  * Quét mới (đúng giá trị) -> đổi giá trị trong game -> Lọc "=" / Đổi / Không đổi / Tăng / Giảm
//    -> khi còn ít kết quả: Ghi (1 lần) hoặc Khóa (giữ liên tục 20 lần/giây).
#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <mach/mach.h>
#import <mach/vm_map.h>
#include <vector>
#include <string.h>
#include <stdint.h>
#include <math.h>

struct Hit { uint64_t addr; int32_t val; };
struct Frz { uint64_t addr; int32_t val; };

static dispatch_queue_t gQ;                 // mọi thao tác quét/khóa chạy trên hàng đợi này
static std::vector<Hit> gHits;
static std::vector<Frz> gFrz;
static dispatch_source_t gTimer = nil;
static const size_t kMaxHits = 3000000;

// ---------------------------------------------------------------- bộ nhớ
static BOOL RdI32(uint64_t a, int32_t* out) {
    vm_size_t got = 0;
    return vm_read_overwrite(mach_task_self(), (vm_address_t)a, 4, (vm_address_t)out, &got) == KERN_SUCCESS && got == 4;
}
static BOOL WrI32(uint64_t a, int32_t v) {
    return vm_write(mach_task_self(), (vm_address_t)a, (vm_offset_t)&v, 4) == KERN_SUCCESS;
}

// Duyệt các vùng RW không-exec, bỏ stack / IOKit / GPU.
template <class F> static void ForEachRegion(F fn) {
    vm_address_t addr = 0;
    for (;;) {
        vm_size_t size = 0; natural_t depth = 0;
        vm_region_submap_info_data_64_t info; mach_msg_type_number_t cnt;
        kern_return_t kr;
        for (;;) {
            cnt = VM_REGION_SUBMAP_INFO_COUNT_64;
            kr = vm_region_recurse_64(mach_task_self(), &addr, &size, &depth, (vm_region_recurse_info_t)&info, &cnt);
            if (kr != KERN_SUCCESS) return;
            if (info.is_submap) { depth++; continue; }
            break;
        }
        vm_prot_t p = info.protection;
        BOOL ok = (p & VM_PROT_READ) && (p & VM_PROT_WRITE) && !(p & VM_PROT_EXECUTE);
        unsigned tag = info.user_tag;
        if (tag == VM_MEMORY_STACK || tag == VM_MEMORY_IOKIT) ok = NO;
        if (info.share_mode == SM_EMPTY) ok = NO;
        if (ok && size >= 4) fn((uint64_t)addr, (uint64_t)size);
        addr += size;
    }
}

static void ScanRegionChunk(uint64_t base, size_t len, int32_t target, std::vector<uint8_t>& buf) {
    vm_size_t got = 0;
    if (vm_read_overwrite(mach_task_self(), (vm_address_t)base, len, (vm_address_t)buf.data(), &got) != KERN_SUCCESS) return;
    const int32_t* w = (const int32_t*)buf.data();
    size_t n = got / 4;
    for (size_t i = 0; i < n; i++)
        if (w[i] == target && gHits.size() < kMaxHits) gHits.push_back({base + i * 4, target});
}

static void FirstScan(int32_t target) {
    gHits.clear();
    const size_t kChunk = 4u << 20;
    std::vector<uint8_t> buf(kChunk);
    ForEachRegion([&](uint64_t a, uint64_t sz) {
        for (uint64_t off = 0; off < sz; off += kChunk) {
            size_t len = (size_t)MIN((uint64_t)kChunk, sz - off);
            ScanRegionChunk(a + off, len & ~3ull, target, buf);
        }
    });
}

enum Mode { M_EQ, M_CHANGED, M_SAME, M_INC, M_DEC };
static void Refine(Mode m, int32_t target) {
    std::vector<Hit> out; out.reserve(gHits.size() / 4 + 16);
    for (auto& h : gHits) {
        int32_t cur;
        if (!RdI32(h.addr, &cur)) continue;
        BOOL keep = NO;
        switch (m) {
            case M_EQ: keep = cur == target; break;
            case M_CHANGED: keep = cur != h.val; break;
            case M_SAME: keep = cur == h.val; break;
            case M_INC: keep = cur > h.val; break;
            case M_DEC: keep = cur < h.val; break;
        }
        if (keep) out.push_back({h.addr, cur});
    }
    gHits.swap(out);
}

static void EnsureTimer(void) {
    if (gTimer) return;
    gTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, gQ);
    dispatch_source_set_timer(gTimer, DISPATCH_TIME_NOW, 50 * NSEC_PER_MSEC, 5 * NSEC_PER_MSEC);
    dispatch_source_set_event_handler(gTimer, ^{ for (auto& f : gFrz) WrI32(f.addr, f.val); });
    dispatch_resume(gTimer);
}

// ---------------------------------------------------------------- chuyển đổi giá trị
static BOOL ParseVal(NSString* s, int type, int32_t* out) {
    s = [s stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    if (!s.length) return NO;
    if (type == 0) { long long v = s.longLongValue; if (v > INT32_MAX || v < INT32_MIN) return NO; *out = (int32_t)v; return YES; }
    double d = [s stringByReplacingOccurrencesOfString:@"," withString:@"."].doubleValue;
    double r = round(d * 65536.0);
    if (r > 2147483647.0 || r < -2147483648.0) return NO;
    *out = (int32_t)r; return YES;
}
static NSString* Fmt(int32_t raw, int type) {
    return type == 0 ? [NSString stringWithFormat:@"%d", raw] : [NSString stringWithFormat:@"%.3f", raw / 65536.0];
}

// ---------------------------------------------------------------- UI
@interface AMWindow : UIWindow @end
@implementation AMWindow
- (UIView*)hitTest:(CGPoint)p withEvent:(UIEvent*)e {
    UIView* v = [super hitTest:p withEvent:e];
    return (v == self || v == self.rootViewController.view) ? nil : v;
}
@end

static UIWindow* gPrevKey = nil;

@interface AMVC : UIViewController <UITextFieldDelegate>
@property (nonatomic, strong) UIButton* fab;
@property (nonatomic, strong) UIScrollView* panel;
@property (nonatomic, strong) UISegmentedControl* seg;
@property (nonatomic, strong) UITextField* scanF;
@property (nonatomic, strong) UITextField* writeF;
@property (nonatomic, strong) UILabel* status;
@property (nonatomic, strong) UITextView* list;
@property (nonatomic, assign) BOOL busy;
@end

@implementation AMVC
- (BOOL)shouldAutorotate { return YES; }
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskAll; }
- (void)loadView { UIView* v = [UIView new]; v.backgroundColor = UIColor.clearColor; self.view = v; }

- (UIButton*)btn:(NSString*)t sel:(SEL)a {
    UIButton* b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setTitle:t forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:12]; b.titleLabel.adjustsFontSizeToFitWidth = YES;
    b.backgroundColor = [UIColor colorWithWhite:0.25 alpha:1]; b.layer.cornerRadius = 6;
    [b setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    [b addTarget:self action:a forControlEvents:UIControlEventTouchUpInside];
    [self.panel addSubview:b]; return b;
}
- (UITextField*)field:(NSString*)ph {
    UITextField* f = [UITextField new]; f.placeholder = ph; f.borderStyle = UITextBorderStyleRoundedRect;
    f.keyboardType = UIKeyboardTypeNumbersAndPunctuation; f.delegate = self; f.font = [UIFont systemFontOfSize:14];
    f.textColor = UIColor.blackColor; f.backgroundColor = UIColor.whiteColor;
    [self.panel addSubview:f]; return f;
}
- (BOOL)textFieldShouldReturn:(UITextField*)f { [f resignFirstResponder]; return YES; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.fab = [UIButton buttonWithType:UIButtonTypeSystem];
    self.fab.frame = CGRectMake(20, 90, 48, 48);
    self.fab.backgroundColor = [UIColor colorWithRed:0.6 green:0.1 blue:0.1 alpha:0.9];
    self.fab.layer.cornerRadius = 24;
    [self.fab setTitle:@"⚔️" forState:UIControlStateNormal];
    self.fab.titleLabel.font = [UIFont systemFontOfSize:24];
    [self.fab addTarget:self action:@selector(toggle) forControlEvents:UIControlEventTouchUpInside];
    [self.fab addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(drag:)]];
    [self.view addSubview:self.fab];

    self.panel = [UIScrollView new];
    self.panel.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.96];
    self.panel.layer.cornerRadius = 10; self.panel.hidden = YES;
    [self.view addSubview:self.panel];

    self.seg = [[UISegmentedControl alloc] initWithItems:@[@"INT (số nguyên)", @"FIX (÷65536)"]];
    self.seg.selectedSegmentIndex = 1; [self.panel addSubview:self.seg];
    self.scanF = [self field:@"Giá trị cần tìm (vd 100)"];
    self.writeF = [self field:@"Giá trị ghi/khóa (vd 999999)"];
    [self btn:@"Quét mới" sel:@selector(doNew)].tag = 201;
    [self btn:@"Lọc =" sel:@selector(doEq)].tag = 202;
    [self btn:@"Đổi" sel:@selector(doChanged)].tag = 203;
    [self btn:@"Giữ nguyên" sel:@selector(doSame)].tag = 204;
    [self btn:@"Tăng" sel:@selector(doInc)].tag = 205;
    [self btn:@"Giảm" sel:@selector(doDec)].tag = 206;
    [self btn:@"Ghi" sel:@selector(doWrite)].tag = 211;
    [self btn:@"Khóa" sel:@selector(doFreeze)].tag = 212;
    [self btn:@"Bỏ khóa hết" sel:@selector(doUnfreeze)].tag = 213;
    [self btn:@"Đóng" sel:@selector(toggle)].tag = 214;

    self.status = [UILabel new]; self.status.textColor = UIColor.yellowColor;
    self.status.font = [UIFont systemFontOfSize:12]; self.status.numberOfLines = 2;
    self.status.text = @"Nhập giá trị hiện tại trong game rồi bấm Quét mới.";
    [self.panel addSubview:self.status];

    self.list = [UITextView new]; self.list.editable = NO; self.list.backgroundColor = UIColor.blackColor;
    self.list.textColor = [UIColor colorWithRed:0.7 green:1 blue:0.7 alpha:1];
    self.list.font = [UIFont fontWithName:@"Menlo" size:10];
    [self.panel addSubview:self.list];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect b = self.view.bounds; UIEdgeInsets si = self.view.safeAreaInsets;
    CGFloat pw = MIN(b.size.width - si.left - si.right - 16, 520);
    CGFloat ph = b.size.height - si.top - si.bottom - 16;
    self.panel.frame = CGRectMake(si.left + 8, si.top + 8, pw, ph);
    CGFloat w = pw - 12, y = 6, x0 = 6;
    self.seg.frame = CGRectMake(x0, y, w, 28); y += 34;
    self.scanF.frame = CGRectMake(x0, y, w, 30); y += 36;
    CGFloat bw = (w - 5 * 4) / 6.0;
    for (int i = 0; i < 6; i++) [self.panel viewWithTag:201 + i].frame = CGRectMake(x0 + i * (bw + 4), y, bw, 30);
    y += 36;
    self.status.frame = CGRectMake(x0, y, w, 34); y += 38;
    self.writeF.frame = CGRectMake(x0, y, w, 30); y += 36;
    CGFloat bw2 = (w - 3 * 4) / 4.0;
    for (int i = 0; i < 4; i++) [self.panel viewWithTag:211 + i].frame = CGRectMake(x0 + i * (bw2 + 4), y, bw2, 30);
    y += 36;
    self.list.frame = CGRectMake(x0, y, w, 190); y += 196;
    self.panel.contentSize = CGSizeMake(pw, y + 6);
}

- (void)drag:(UIPanGestureRecognizer*)g {
    CGPoint t = [g translationInView:self.view];
    self.fab.center = CGPointMake(self.fab.center.x + t.x, self.fab.center.y + t.y);
    [g setTranslation:CGPointMake(0, 0) inView:self.view];
}
- (void)toggle {
    self.panel.hidden = !self.panel.hidden;
    if (!self.panel.hidden) { gPrevKey = UIApplication.sharedApplication.keyWindow; [self.view.window makeKeyWindow]; }
    else { [self.view endEditing:YES]; if (gPrevKey) [gPrevKey makeKeyWindow]; }
}

- (int)type { return (int)self.seg.selectedSegmentIndex; }
- (void)postStatus:(NSString*)s { dispatch_async(dispatch_get_main_queue(), ^{ self.status.text = s; }); }

- (void)refreshList {
    int type = [self type];
    dispatch_async(gQ, ^{
        NSMutableString* o = [NSMutableString string];
        NSUInteger n = gHits.size();
        [o appendFormat:@"Kết quả: %lu | đang khóa: %lu\n", (unsigned long)n, (unsigned long)gFrz.size()];
        for (NSUInteger i = 0; i < n && i < 40; i++) {
            int32_t cur = 0; BOOL ok = RdI32(gHits[i].addr, &cur);
            [o appendFormat:@"%llx  %@\n", (unsigned long long)gHits[i].addr, ok ? Fmt(cur, type) : @"?"];
        }
        if (n > 40) [o appendString:@"...\n"];
        dispatch_async(dispatch_get_main_queue(), ^{ self.list.text = o; });
    });
}

- (void)runScan:(BOOL)first mode:(Mode)m needValue:(BOOL)need {
    if (self.busy) return;
    int type = [self type]; int32_t v = 0;
    if (need && !ParseVal(self.scanF.text, type, &v)) { self.status.text = @"Giá trị không hợp lệ."; return; }
    [self.view endEditing:YES];
    self.busy = YES; self.status.text = first ? @"Đang quét bộ nhớ..." : @"Đang lọc...";
    dispatch_async(gQ, ^{
        if (first) FirstScan(v); else Refine(m, v);
        NSString* s = [NSString stringWithFormat:@"Còn %lu kết quả.%@", (unsigned long)gHits.size(),
            gHits.size() > 200 ? @" Đổi giá trị trong game rồi lọc tiếp." : @""];
        self.busy = NO;
        [self postStatus:s]; [self refreshList];
    });
}
- (void)doNew { [self runScan:YES mode:M_EQ needValue:YES]; }
- (void)doEq { [self runScan:NO mode:M_EQ needValue:YES]; }
- (void)doChanged { [self runScan:NO mode:M_CHANGED needValue:NO]; }
- (void)doSame { [self runScan:NO mode:M_SAME needValue:NO]; }
- (void)doInc { [self runScan:NO mode:M_INC needValue:NO]; }
- (void)doDec { [self runScan:NO mode:M_DEC needValue:NO]; }

- (void)applyWrite:(BOOL)freeze {
    int type = [self type]; int32_t v;
    if (!ParseVal(self.writeF.text, type, &v)) { self.status.text = @"Giá trị ghi không hợp lệ."; return; }
    [self.view endEditing:YES];
    dispatch_async(gQ, ^{
        NSUInteger n = 0, cap = freeze ? 500 : 5000;
        if (gHits.size() > cap) { [self postStatus:[NSString stringWithFormat:@"Còn %lu kết quả, quá nhiều (tối đa %lu). Lọc thêm trước.",
                                  (unsigned long)gHits.size(), (unsigned long)cap]]; return; }
        for (auto& h : gHits) {
            if (!WrI32(h.addr, v)) continue;
            n++;
            if (freeze) gFrz.push_back({h.addr, v});
        }
        if (freeze && !gFrz.empty()) EnsureTimer();
        [self postStatus:[NSString stringWithFormat:@"%@ %lu địa chỉ.", freeze ? @"Đã khóa" : @"Đã ghi", (unsigned long)n]];
        [self refreshList];
    });
}
- (void)doWrite { [self applyWrite:NO]; }
- (void)doFreeze { [self applyWrite:YES]; }
- (void)doUnfreeze { dispatch_async(gQ, ^{ gFrz.clear(); [self postStatus:@"Đã bỏ khóa hết."]; [self refreshList]; }); }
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

__attribute__((constructor)) static void AbsolumMemInit(void) {
    gQ = dispatch_queue_create("absolummem.q", DISPATCH_QUEUE_SERIAL);
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil
        queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification*) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ ShowUI(); });
        }];
}
