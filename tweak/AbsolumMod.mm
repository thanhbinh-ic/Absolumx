// AbsolumMod.mm v2 — tweak dylib cho Absolum (iOS, .NET/MonoGame Full-AOT).
// Binary không export mono_*, không có interpreter => không hook được bằng Mono API
// (v1 cũ: AbsolumMod_v1_mono.mm.old). v2 vá Save.bin NGAY KHI DYLIB NẠP — constructor
// chạy trước khi game đọc save — nên mọi tính năng có hiệu lực từ lúc vào game.
// Cấu hình: struct Config trong AbsolumSavePatch.hpp.
//
// Bất tử        : DamageTaken x0 + AssistMode damageReceived=0 + Life 9999 + Revive + Heal x100
// Tăng sát thương: AssistMode damageBonus + CO_NonRitual/RitualDamage (mặc định x10)
// Mana vô hạn   : CO_ManaGain x100 (mỗi lần nhận mana đầy thanh)
// Vô hạn tiền   : hubGold 999999, Gold trong run, CO_CrystalDropped x100, giá shop x0.01
// Tuyệt kỹ      : Ulti/starCount/continues + trainingConfig.infiniteSpecial (+ mana đầy)
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#include "AbsolumSavePatch.hpp"

static asp::Config gCfg;

static BOOL PatchFile(NSString* path) {
    NSData* d = [NSData dataWithContentsOfFile:path];
    if (!d.length) return NO;
    asp::Bytes in((const uint8_t*)d.bytes, (const uint8_t*)d.bytes + d.length), out;
    asp::Patcher p; p.c = gCfg;
    if (!p.patchSave(in, out)) { NSLog(@"[AbsolumMod] khong parse duoc %@ - bo qua", path.lastPathComponent); return NO; }
    if (out == in) return YES;
    NSString* bak = [path stringByAppendingString:@".absolummod.bak"];
    NSFileManager* fm = NSFileManager.defaultManager;
    if (![fm fileExistsAtPath:bak]) [fm copyItemAtPath:path toPath:bak error:nil];
    NSData* nd = [NSData dataWithBytes:out.data() length:out.size()];
    BOOL ok = [nd writeToFile:path atomically:YES];
    NSLog(@"[AbsolumMod] %@ %@ (%lu -> %lu byte)", ok ? @"da va" : @"LOI ghi", path.lastPathComponent,
          (unsigned long)in.size(), (unsigned long)out.size());
    return ok;
}

static void PatchAll(void) {
    @autoreleasepool {
        NSFileManager* fm = NSFileManager.defaultManager;
        NSString* lib = [NSHomeDirectory() stringByAppendingPathComponent:@"Library"];
        for (NSString* dir in [fm contentsOfDirectoryAtPath:lib error:nil] ?: @[]) {
            if (![dir hasPrefix:@"Absolum_SaveGame"]) continue;
            NSString* base = [lib stringByAppendingPathComponent:dir];
            for (NSString* name in @[@"Save.bin", @"Save.temp.bin"]) {
                NSString* f = [base stringByAppendingPathComponent:name];
                if ([fm fileExistsAtPath:f]) PatchFile(f);
            }
        }
    }
}

__attribute__((constructor)) static void AbsolumModInit(void) {
    PatchAll();   // trước khi game đọc save
    NSNotificationCenter* nc = NSNotificationCenter.defaultCenter;
    // Nạp lại giá trị đã tiêu hao cho lần mở sau (đợi game ghi save xong rồi mới vá).
    [nc addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:nil
                usingBlock:^(NSNotification*) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC),
                       dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{ PatchAll(); });
    }];
}
