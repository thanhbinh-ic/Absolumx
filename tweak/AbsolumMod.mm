// AbsolumMod.mm — tweak sideload cho game Absolum v2.0
// ===========================================================================
// BỐI CẢNH THẬT (đã xác minh offline từ repo thanhbinh-ic/Absolumx):
//  * Game là .NET/MonoGame Full-AOT (GuardCrushGames), KHÔNG phải Unity IL2CPP.
//    Binary `Absolum` không export symbol mono_* nào (lief: 715 export, 0 mono_*),
//    nên dlsym mono_runtime_invoke THẤT BẠI — đó là lý do v1.0 không có chức
//    năng nào hoạt động. Game cũng KHÔNG dùng interpreter cho code chính.
//  * Hướng save-patch (v1.1) cũng đã thử: file Save.patched.bin chép vào thì
//    game chơi mới luôn (không rõ nguyên nhân — có thể do 1 giá trị Fix tràn
//    int32, vd Gold 99999 -> raw 6.553.534.464 > INT32_MAX), và huynh không
//    muốn cơ chế đè file save. BỎ HẲN cả hai hướng đó.
//  * Hướng v2.0: game CÓ SẴN hệ Assist Mode (menu Tạm dừng -> "Tùy chọn hỗ
//    trợ", 2 thanh trượt Sát thương nhận vào / Sát thương gây ra). Hai thanh
//    đó ghi vào 2 field int của object AssistModeModifier trong heap:
//        [vtable ptr (8 byte)][damageBonusMultiplier int32 (+8)]
//                             [damageReceivedMultiplier int32 (+12)]
//    Code game đọc: get_damage_multiplier() = damageBonusMultiplier / 100,
//    get_damage_received_multiplier() = damageReceivedMultiplier / 100
//    (cả hai tự trả 1 khi game.IsOnline — chỉ chơi đơn/offline).
//    Trong save thật của huynh cả hai đang = 100/100.
//  * Dylib v2.0 KHÔNG gọi mono, KHÔNG đụng file save: nó quét heap tìm các
//    object AssistModeModifier (nhận dạng bằng vtable ptr trỏ vào __DATA của
//    chính binary + 2 field int kề nhau), rồi ghi thẳng giá trị mới vào bộ
//    nhớ. Quét lại mỗi 2s để bắt object mới khi game load lại save.
//  * Sát thương gây ra: 100%..1000% (x1..x10) — damageBonusMultiplier 100..1000.
//    Sát thương nhận vào: 0%..100% — damageReceivedMultiplier 0..100.
//    damageReceivedMultiplier = 0 cho ra hệ số 0 ở đường Assist chính, tức
//    gần như không nhận dame (đường Character riêng kẹp tối thiểu 0.1 nhưng
//    nhân với 0 vẫn = 0).
//  * CHƯA BIÊN DỊCH, CHƯA TEST LIVE. Build bằng GitHub Actions
//    (tweak/build-dylib.yml, macos-15) rồi tiêm bằng Esign như trước.
//    Chỉ chơi đơn / offline.
//
// Cách hoạt động:
//  * Dylib tiêm bằng LC_LOAD_DYLIB, KHÔNG cần jailbreak, KHÔNG dùng Substrate.
//  * Nút nổi ⚔️ (đã chứng minh hiện được ở v1.0) mở menu. Công tắc chính BẬT
//    mặc định; timer 2s quét lại heap + ghi lại giá trị đã chọn.
//  * Tắt công tắc chính = ghi lại 100/100 (đúng mặc định game) rồi dừng timer.
//  * Đóng menu sẽ tự ẩn nút nổi; chạm 3 ngón tay 3 lần để hiện lại.
//
// Build trên macOS (xem build.sh):
//   clang++ -arch arm64 -arch arm64e -isysroot $(xcrun --sdk iphoneos --show-sdk-path)
//           -miphoneos-version-min=15.0 -dynamiclib -fobjc-arc
//           -framework UIKit -framework Foundation -framework CoreGraphics
//           -install_name @executable_path/Frameworks/AbsolumMod.dylib
//           -o AbsolumMod.dylib AbsolumMod.mm

#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <mach/mach.h>
#import <mach/vm_map.h>
// iOS SDK KHÔNG có mach_vm_region trong header public: <mach/mach_vm.h>
// trên iOS chỉ chứa `#error mach_vm.h unsupported.` nên KHÔNG được include.
// Symbol vẫn có trong libSystem, khai báo tay đúng prototype MIG.
// File là .mm (ObjC++) nên phải bọc extern "C", không thì tên hàm bị
// mangle kiểu C++ và link sẽ không tìm thấy symbol.
extern "C" kern_return_t mach_vm_region(vm_map_t target_task,
                                        mach_vm_address_t *address,
                                        mach_vm_size_t *size,
                                        vm_region_flavor_t flavor,
                                        vm_region_info_t info,
                                        mach_msg_type_number_t *infoCnt,
                                        mach_port_t *object_name);
#import <mach-o/dyld.h>
#import <mach-o/getsect.h>
#import <mach-o/loader.h>
#import <string.h>
#import <stdint.h>
#import <stdlib.h>

// ===========================================================================
// Engine v2: quét heap tìm AssistModeModifier, ghi 2 field int trực tiếp.
// ===========================================================================
static vm_address_t gDataLo = 0, gDataHi = 0;   // vùng __DATA (+__DATA_CONST) lúc chạy
static vm_address_t gTextLo = 0, gTextHi = 0;   // vùng __TEXT lúc chạy (để loại khỏi quét)
static BOOL gScanning = NO;                     // chống tick quét chồng nhau
static vm_address_t gModAddrs[8];
static int gModCount = 0;
static int gLastDmg = 1000, gLastRecv = 0;      // giá trị đã ghi lần cuối
static int gDamagePct = 1000;                  // 100..1000, mặc định x10
static int gReceivedPct = 0;                   // 0..100, mặc định 0%
static BOOL gMasterOn = YES;

static NSMutableArray<NSString*>* gLogLines = nil;
static void AMLog(NSString* fmt, ...) {
    if (!gLogLines) gLogLines = [NSMutableArray array];
    va_list ap; va_start(ap, fmt);
    NSString* s = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    [gLogLines addObject:s];
    if (gLogLines.count > 6) [gLogLines removeObjectAtIndex:0];
    NSLog(@"[AbsolumMod] %@", s);
}
static NSString* AMLogText(void) {
    if (!gLogLines || gLogLines.count == 0) return @"";
    return [gLogLines componentsJoinedByString:@"\n"];
}

// Lấy vùng __DATA / __DATA_CONST / __TEXT của binary chính (đã cộng slide).
static void AMInitDataRange(void) {
    const struct mach_header_64* mh = (const struct mach_header_64*)_dyld_get_image_header(0);
    unsigned long szData = 0, szDataConst = 0, szText = 0;
    const uint8_t* d = getsegmentdata(mh, "__DATA", &szData);
    const uint8_t* dc = getsegmentdata(mh, "__DATA_CONST", &szDataConst);
    const uint8_t* t = getsegmentdata(mh, "__TEXT", &szText);
    uintptr_t lo = UINTPTR_MAX, hi = 0;
    if (d) { lo = MIN(lo, (uintptr_t)d); hi = MAX(hi, (uintptr_t)d + szData); }
    if (dc) { lo = MIN(lo, (uintptr_t)dc); hi = MAX(hi, (uintptr_t)dc + szDataConst); }
    if (lo != UINTPTR_MAX) { gDataLo = lo; gDataHi = hi; }
    if (t) { gTextLo = (uintptr_t)t; gTextHi = (uintptr_t)t + szText; }
}

// Đọc an toàn 1 vùng nhớ bằng vm_read_overwrite (lỗi thì trả NO, không crash).
static BOOL AMReadMem(vm_address_t addr, vm_size_t size, void* out) {
    vm_size_t got = 0;
    kern_return_t kr = vm_read_overwrite(mach_task_self(), addr, size, (vm_address_t)out, &got);
    return kr == KERN_SUCCESS && got == size;
}

// Ghi 2 int32 vào object AssistModeModifier tại `obj` (+8 dmg, +12 recv).
static void AMWriteMod(vm_address_t obj, int dmg, int recv) {
    int32_t d = (int32_t)dmg, r = (int32_t)recv;
    memcpy((void*)(obj + 8), &d, 4);
    memcpy((void*)(obj + 12), &r, 4);
}

// Kiểm tra 1 địa chỉ còn là object AssistModeModifier hợp lệ không.
static BOOL AMValidMod(vm_address_t obj) {
    uint64_t vptr = 0;
    int32_t d = 0, r = 0;
    if (!AMReadMem(obj, 8, &vptr)) return NO;
    if (vptr < gDataLo || vptr >= gDataHi) return NO;
    if (!AMReadMem(obj + 8, 4, &d) || !AMReadMem(obj + 12, 4, &r)) return NO;
    if (d < 0 || d > 100000 || r < 0 || r > 100000) return NO;
    return YES;
}

// Quét 1 region: tìm cặp int32 (a,b) với a,b nằm trong 2 mẫu đang tìm
// (mặc định 100/100 hoặc giá trị đã ghi lần cuối), có 8 byte trước đó là
// con trỏ vào __DATA. Gom theo vtable ptr, trả nhóm đông nhất.
static void AMScanRegion(vm_address_t base, vm_size_t size,
                         int wantA, int wantB, int wantA2, int wantB2,
                         vm_address_t* outAddrs, int* outCount) {
    const vm_size_t CHUNK = 1 << 20; // 1 MB
    uint8_t* buf = (uint8_t*)malloc(CHUNK + 16);
    if (!buf) return;
    vm_size_t off = 0;
    // bảng gom nhóm theo vtable ptr (tối đa 64 nhóm)
    uint64_t grpPtr[64]; vm_address_t grpAddr[64][8]; int grpCnt[64]; int nGrp = 0;
    while (off < size) {
        vm_size_t n = MIN(CHUNK, size - off);
        vm_size_t got = 0;
        kern_return_t kr = vm_read_overwrite(mach_task_self(), base + off, n,
                                             (vm_address_t)buf, &got);
        if (kr != KERN_SUCCESS || got == 0) break;
        // quét cặp int32 trong buf (cần 8 byte trước đó -> bắt đầu từ 8)
        for (vm_size_t i = 8; i + 8 <= got; i += 4) {
            int32_t a, b;
            memcpy(&a, buf + i, 4);
            memcpy(&b, buf + i + 4, 4);
            BOOL match = (a == wantA && b == wantB) || (a == wantA2 && b == wantB2);
            if (!match) continue;
            uint64_t vptr = 0;
            memcpy(&vptr, buf + i - 8, 8);
            if (vptr < gDataLo || vptr >= gDataHi) continue;
            vm_address_t obj = base + off + i - 8;
            int g = -1;
            for (int k = 0; k < nGrp; k++) if (grpPtr[k] == vptr) { g = k; break; }
            if (g < 0) {
                if (nGrp >= 64) continue;
                g = nGrp++;
                grpPtr[g] = vptr; grpCnt[g] = 0;
            }
            if (grpCnt[g] < 8) grpAddr[g][grpCnt[g]++] = obj;
        }
        if (got < n) break;
        off += got;
        // giữ 16 byte cuối để cặp int32 cắt ngang chunk không bị sót:
        // (đơn giản: lùi lại 16 byte ở chunk sau)
        if (off < size) off -= 16;
    }
    free(buf);
    // nhóm đông nhất
    int best = -1;
    for (int k = 0; k < nGrp; k++) if (best < 0 || grpCnt[k] > grpCnt[best]) best = k;
    *outCount = 0;
    if (best >= 0) {
        for (int k = 0; k < grpCnt[best] && *outCount < 8; k++)
            outAddrs[(*outCount)++] = grpAddr[best][k];
    }
}

// Quét toàn bộ heap (vùng private, đọc được, không thực thi, ngoài binary).
static int AMScanAll(void) {
    vm_address_t addrs[8]; int count = 0;
    // mach_vm_region nhận mach_vm_address_t*/mach_vm_size_t* (unsigned long
    // long*); dùng vm_address_t (unsigned long*) sẽ lỗi "no matching
    // function" dù cùng 64-bit, vì C++ không chuyển đổi giữa 2 kiểu con trỏ.
    mach_vm_address_t addr = 0;
    mach_vm_size_t size = 0;
    uint32_t depth = 0;
    while (1) {
        vm_region_basic_info_64 info;
        mach_msg_type_number_t cnt = VM_REGION_BASIC_INFO_COUNT_64;
        mach_port_t obj = MACH_PORT_NULL;
        kern_return_t kr = mach_vm_region(mach_task_self(), &addr, &size,
                                          VM_REGION_BASIC_INFO_64,
                                          (vm_region_info_t)&info, &cnt, &obj);
        if (kr != KERN_SUCCESS) break;
        BOOL readable = (info.protection & VM_PROT_READ) != 0;
        BOOL executable = (info.protection & VM_PROT_EXECUTE) != 0;
        // loại vùng thuộc chính binary (code + data) — object game nằm ở heap
        BOOL inImage = (addr >= gTextLo && addr < gTextHi) ||
                       (addr >= gDataLo && addr < gDataHi);
        // vm_region_basic_info_64 không có field share_mode (chỉ có
        // `shared` boolean); vùng heap cần quét là vùng private.
        if (readable && !executable && !inImage && !info.shared &&
            size > 0 && size <= (512ULL << 20)) {
            vm_address_t found[8]; int n = 0;
            AMScanRegion(addr, size, 100, 100, gLastDmg, gLastRecv, found, &n);
            for (int i = 0; i < n && count < 8; i++) {
                BOOL dup = NO;
                for (int j = 0; j < count; j++) if (addrs[j] == found[i]) dup = YES;
                if (!dup) addrs[count++] = found[i];
            }
        }
        addr += size;
        if (++depth > 100000) break; // an toàn, tránh vòng lặp vô hạn
    }
    if (count > 0) {
        memcpy(gModAddrs, addrs, sizeof(vm_address_t) * count);
        gModCount = count;
    }
    return count;
}

// Ghi giá trị hiện tại vào mọi object đã biết; quét lại nếu chưa có object.
static void AMApplyAssist(void) {
    if (!gMasterOn) return;
    // lọc lại các object đã biết (GC có thể dời object)
    int kept = 0;
    for (int i = 0; i < gModCount; i++) {
        if (AMValidMod(gModAddrs[i])) gModAddrs[kept++] = gModAddrs[i];
    }
    gModCount = kept;
    if (gModCount == 0) {
        int n = AMScanAll();
        if (n > 0) AMLog(@"Tim thay %d object AssistMode", n);
    }
    for (int i = 0; i < gModCount; i++) AMWriteMod(gModAddrs[i], gDamagePct, gReceivedPct);
    if (gModCount > 0) { gLastDmg = gDamagePct; gLastRecv = gReceivedPct; }
}

// Khôi phục mặc định game (100/100).
static void AMRestoreDefaults(void) {
    for (int i = 0; i < gModCount; i++)
        if (AMValidMod(gModAddrs[i])) AMWriteMod(gModAddrs[i], 100, 100);
    gLastDmg = 100; gLastRecv = 100;
}

// Đọc lại giá trị hiện tại từ object đầu tiên (để hiển thị xác nhận).
static BOOL AMReadBack(int* dmg, int* recv) {
    if (gModCount == 0) return NO;
    int32_t d = 0, r = 0;
    if (!AMReadMem(gModAddrs[0] + 8, 4, &d) || !AMReadMem(gModAddrs[0] + 12, 4, &r)) return NO;
    *dmg = d; *recv = r;
    return YES;
}

// ===========================================================================
// GIAO DIỆN — nút nổi + menu (theo mẫu DSSlasherMod v4 / AbsolumMod v1)
// ===========================================================================
static UIWindow* gFloatWindow = nil;
static UIButton* gFloatButton = nil;
static UIWindow* gMenuWindow = nil;
static UILabel* gStatusLabel = nil;
static UILabel* gDamageLabel = nil;
static UILabel* gRecvLabel = nil;
static NSTimer* gAutoTimer = nil;

static void AMRefreshStatus(void) {
    int rd = -1, rr = -1;
    BOOL ok = AMReadBack(&rd, &rr);
    NSString* t = [NSString stringWithFormat:
        @"AssistMode: tim thay %d object\nDat: dame %d%% | nhan %d%%\nDoc lai tu bo nho: %@\n%@",
        gModCount, gDamagePct, gReceivedPct,
        ok ? [NSString stringWithFormat:@"dame %d%% | nhan %d%%", rd, rr] : @"(chua tim thay)",
        AMLogText()];
    dispatch_async(dispatch_get_main_queue(), ^{
        if (gStatusLabel) gStatusLabel.text = t;
    });
}

static void AMAutoTick(void) {
    if (!gMasterOn || gScanning) return;
    gScanning = YES;
    // chạy quét/ghi trên hàng đợi nền để không chặn UI
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_BACKGROUND, 0), ^{
        AMApplyAssist();
        gScanning = NO;
        AMRefreshStatus();
    });
}

static void AMStartAutoTimer(void) {
    if (gAutoTimer) return;
    gAutoTimer = [NSTimer scheduledTimerWithTimeInterval:2.0 repeats:YES block:^(NSTimer* t) {
        (void)t;
        AMAutoTick();
    }];
}
static void AMStopAutoTimer(void) {
    [gAutoTimer invalidate];
    gAutoTimer = nil;
}

static UIView* AMRow(UIView* parent, CGFloat y, NSString* title, UIView* control) {
    UILabel* lb = [[UILabel alloc] initWithFrame:CGRectMake(12, y, 190, 34)];
    lb.text = title;
    lb.font = [UIFont systemFontOfSize:15];
    lb.textColor = [UIColor labelColor];
    [parent addSubview:lb];
    control.frame = CGRectMake(210, y, 110, 34);
    [parent addSubview:control];
    return lb;
}

static void AMShowMenu(void);
static void AMHideMenu(void) {
    gMenuWindow.hidden = YES;
    gMenuWindow = nil;
    gStatusLabel = nil;
    gDamageLabel = nil;
    gRecvLabel = nil;
    // Ẩn luôn nút nổi theo mẫu v1; chạm 3 ngón 3 lần để hiện lại.
    gFloatWindow.hidden = YES;
}

static void AMShowMenu(void) {
    if (gMenuWindow) { gMenuWindow.hidden = NO; return; }
    UIWindow* win = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    win.windowLevel = UIWindowLevelAlert + 10;
    win.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.45];
    UIViewController* vc = [[UIViewController alloc] init];
    win.rootViewController = vc;

    UIScrollView* scroll = [[UIScrollView alloc] initWithFrame:win.bounds];
    scroll.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [vc.view addSubview:scroll];
    CGFloat W = [UIScreen mainScreen].bounds.size.width;
    CGFloat panelW = MIN(W - 32, 360);
    CGFloat panelX = (W - panelW) / 2;
    UIView* panel = [[UIView alloc] initWithFrame:CGRectMake(panelX, 60, panelW, 560)];
    panel.backgroundColor = [UIColor systemBackgroundColor];
    panel.layer.cornerRadius = 14;
    [scroll addSubview:panel];
    scroll.contentSize = CGSizeMake(W, 640);

    UILabel* title = [[UILabel alloc] initWithFrame:CGRectMake(12, 10, panelW - 24, 28)];
    title.text = @"⚔️ AbsolumMod v2 — Assist";
    title.font = [UIFont boldSystemFontOfSize:18];
    title.textAlignment = NSTextAlignmentCenter;
    [panel addSubview:title];

    gStatusLabel = [[UILabel alloc] initWithFrame:CGRectMake(12, 42, panelW - 24, 86)];
    gStatusLabel.numberOfLines = 0;
    gStatusLabel.font = [UIFont systemFontOfSize:12];
    gStatusLabel.textColor = [UIColor secondaryLabelColor];
    [panel addSubview:gStatusLabel];
    AMRefreshStatus();

    CGFloat y = 136;
    // Công tắc chính
    UISwitch* masterSw = [[UISwitch alloc] init];
    masterSw.on = gMasterOn;
    if (@available(iOS 14.0, *)) {
        [masterSw addAction:[UIAction actionWithHandler:^(__kindof UIAction* a) {
            gMasterOn = ((UISwitch*)a.sender).isOn;
            if (gMasterOn) { AMStartAutoTimer(); AMAutoTick(); }
            else { AMRestoreDefaults(); AMStopAutoTimer(); }
            AMRefreshStatus();
        }] forControlEvents:UIControlEventValueChanged];
    }
    AMRow(panel, y, @"⚔️ Bật mod Assist", masterSw); y += 42;

    // Sát thương gây ra: 100..1000% (bước 100)
    UIStepper* dmgSt = [[UIStepper alloc] init];
    dmgSt.minimumValue = 100; dmgSt.maximumValue = 1000; dmgSt.stepValue = 100; dmgSt.value = gDamagePct;
    gDamageLabel = [[UILabel alloc] initWithFrame:CGRectMake(12, y, 190, 34)];
    gDamageLabel.text = [NSString stringWithFormat:@"⚔️ Dame gây ra: %d%%", gDamagePct];
    gDamageLabel.font = [UIFont systemFontOfSize:15];
    [panel addSubview:gDamageLabel];
    dmgSt.frame = CGRectMake(210, y, 110, 34);
    [panel addSubview:dmgSt];
    if (@available(iOS 14.0, *)) {
        [dmgSt addAction:[UIAction actionWithHandler:^(__kindof UIAction* a) {
            UIStepper* s = (UIStepper*)a.sender;
            gDamagePct = (int)s.value;
            gDamageLabel.text = [NSString stringWithFormat:@"⚔️ Dame gây ra: %d%%", gDamagePct];
            if (gMasterOn) AMAutoTick();
            AMRefreshStatus();
        }] forControlEvents:UIControlEventValueChanged];
    }
    y += 42;

    // Sát thương nhận vào: 0..100% (bước 10)
    UIStepper* recvSt = [[UIStepper alloc] init];
    recvSt.minimumValue = 0; recvSt.maximumValue = 100; recvSt.stepValue = 10; recvSt.value = gReceivedPct;
    gRecvLabel = [[UILabel alloc] initWithFrame:CGRectMake(12, y, 190, 34)];
    gRecvLabel.text = [NSString stringWithFormat:@"🛡️ Dame nhận vào: %d%%", gReceivedPct];
    gRecvLabel.font = [UIFont systemFontOfSize:15];
    [panel addSubview:gRecvLabel];
    recvSt.frame = CGRectMake(210, y, 110, 34);
    [panel addSubview:recvSt];
    if (@available(iOS 14.0, *)) {
        [recvSt addAction:[UIAction actionWithHandler:^(__kindof UIAction* a) {
            UIStepper* s = (UIStepper*)a.sender;
            gReceivedPct = (int)s.value;
            gRecvLabel.text = [NSString stringWithFormat:@"🛡️ Dame nhận vào: %d%%", gReceivedPct];
            if (gMasterOn) AMAutoTick();
            AMRefreshStatus();
        }] forControlEvents:UIControlEventValueChanged];
    }
    y += 48;

    UIButton* (^makeBtn)(NSString*, CGFloat) = ^UIButton*(NSString* t, CGFloat yy) {
        UIButton* b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = CGRectMake(12, yy, panelW - 24, 38);
        [b setTitle:t forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont boldSystemFontOfSize:15];
        b.backgroundColor = [UIColor systemGray5Color];
        b.layer.cornerRadius = 8;
        [panel addSubview:b];
        return b;
    };
    UIButton* scanBtn = makeBtn(@"🔍 Quét lại AssistMode", y); y += 46;
    if (@available(iOS 14.0, *)) {
        [scanBtn addAction:[UIAction actionWithHandler:^(__kindof UIAction* a) {
            (void)a;
            gModCount = 0; // quên object cũ, quét lại từ đầu
            AMLog(@"Dang quet lai heap...");
            AMAutoTick();
            AMRefreshStatus();
        }] forControlEvents:UIControlEventTouchUpInside];
    }
    UIButton* restoreBtn = makeBtn(@"↩️ Khôi phục 100% / 100%", y); y += 46;
    if (@available(iOS 14.0, *)) {
        [restoreBtn addAction:[UIAction actionWithHandler:^(__kindof UIAction* a) {
            (void)a;
            AMRestoreDefaults();
            AMLog(@"Da khoi phuc 100/100");
            AMRefreshStatus();
        }] forControlEvents:UIControlEventTouchUpInside];
    }
    UIButton* closeBtn = makeBtn(@"Đóng menu (ẩn nút nổi)", y); y += 46;
    if (@available(iOS 14.0, *)) {
        [closeBtn addAction:[UIAction actionWithHandler:^(__kindof UIAction* a) {
            (void)a;
            AMHideMenu();
        }] forControlEvents:UIControlEventTouchUpInside];
    }
    panel.frame = CGRectMake(panelX, 60, panelW, y + 12);

    gMenuWindow = win;
    win.hidden = NO;
}

// Khai báo trước để AMCreateFloatButton dùng được (implementation ở dưới).
@interface AMTapTarget : NSObject
+ (instancetype)shared;
- (void)handleTripleTap;
@end
@interface UIButton (AMDrag)
- (void)am_drag:(UIPanGestureRecognizer*)pan;
@end

static void AMCreateFloatButton(void) {
    if (gFloatWindow) { gFloatWindow.hidden = NO; return; }
    UIWindow* win = [[UIWindow alloc] initWithFrame:CGRectMake(0, 120, 54, 54)];
    win.windowLevel = UIWindowLevelAlert + 5;
    win.backgroundColor = [UIColor clearColor];
    UIButton* btn = [UIButton buttonWithType:UIButtonTypeCustom];
    btn.frame = CGRectMake(0, 0, 54, 54);
    [btn setTitle:@"⚔️" forState:UIControlStateNormal];
    btn.titleLabel.font = [UIFont systemFontOfSize:26];
    btn.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.55];
    btn.layer.cornerRadius = 27;
    btn.clipsToBounds = YES;
    if (@available(iOS 14.0, *)) {
        [btn addAction:[UIAction actionWithHandler:^(__kindof UIAction* a) {
            (void)a;
            AMShowMenu();
        }] forControlEvents:UIControlEventTouchUpInside];
    }
    UIPanGestureRecognizer* pan = [[UIPanGestureRecognizer alloc] initWithTarget:btn action:@selector(am_drag:)];
    [btn addGestureRecognizer:pan];
    [win addSubview:btn];
    gFloatWindow = win;
    gFloatButton = btn;
    win.hidden = NO;

    // Chạm 3 ngón tay 3 lần vào màn hình để hiện lại nút nổi sau khi ẩn.
    dispatch_async(dispatch_get_main_queue(), ^{
        UIWindow* keyWin = [UIApplication sharedApplication].keyWindow;
        if (keyWin) {
            UITapGestureRecognizer* triple = [[UITapGestureRecognizer alloc]
                initWithTarget:[AMTapTarget shared] action:@selector(handleTripleTap)];
            triple.numberOfTouchesRequired = 3;
            triple.numberOfTapsRequired = 3;
            triple.cancelsTouchesInView = NO;
            [keyWin addGestureRecognizer:triple];
        }
    });
}

@implementation AMTapTarget
+ (instancetype)shared {
    static AMTapTarget* s = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [[AMTapTarget alloc] init]; });
    return s;
}
- (void)handleTripleTap {
    AMCreateFloatButton();
}
@end

@implementation UIButton (AMDrag)
- (void)am_drag:(UIPanGestureRecognizer*)pan {
    UIWindow* win = self.window;
    if (!win) return;
    CGPoint t = [pan translationInView:win.superview ?: win];
    if (pan.state == UIGestureRecognizerStateChanged) {
        CGPoint c = win.center;
        c.x += t.x; c.y += t.y;
        CGSize scr = [UIScreen mainScreen].bounds.size;
        c.x = MAX(27, MIN(scr.width - 27, c.x));
        c.y = MAX(27, MIN(scr.height - 27, c.y));
        win.center = c;
        [pan setTranslation:CGPointZero inView:win.superview ?: win];
    }
}
@end

// --- khởi động ---------------------------------------------------------------
static void AMSetup(void) {
    AMInitDataRange();
    AMCreateFloatButton();
    // Quét lần đầu sau 2s (đợi game load save), rồi timer 2s quét/ghi lại.
    AMStartAutoTimer();
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC)),
                   dispatch_get_global_queue(QOS_CLASS_BACKGROUND, 0), ^{
        AMAutoTick();
    });
}

__attribute__((constructor))
static void AbsolumModInit(void) {
    NSLog(@"[AbsolumMod] loaded v2 (heap AssistMode)");
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        AMSetup();
    });
}
