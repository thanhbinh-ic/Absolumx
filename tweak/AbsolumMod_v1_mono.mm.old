// AbsolumMod.mm — tweak sideload cho game Absolum (Apple Arcade, .NET/MonoGame AOT, iOS)
// ===========================================================================
// BỐI CẢNH THẬT (đã xác minh offline từ repo thanhbinh-ic/Absolumx, commit
// 350756b, bằng dnfile + ilspycmd 8.2 — xem ../ANALYSIS.md):
//  * Game KHÔNG phải Unity IL2CPP mà là .NET/MonoGame AOT của GuardCrushGames.
//    Logic nằm trong Absolum.dll (2175 type, 14567 hàm), namespace chính
//    GuardCrushGames.TheGame; binary native `Absolum` 38 MB là Mono runtime
//    link tĩnh + code AOT.
//  * Máu gọi là Life, kiểu Fix (struct, 1 field int `raw`, thang 65536 =
//    FRACTION_RANGE, tức Fix(1) có raw = 65536). Body::Life/MaxLife,
//    Body::Mana/MaxMana là property đọc qua get_current_stat_value("Life")
//    / set_dynamic_stat_value("Life", value).
//  * Sát thương: game::get_damage_multiplier nhân thêm
//    SaveGame.slot.AssistModeModifier[playerId].get_damage_multiplier()
//    (= damageBonusMultiplier / 100) và .get_damage_received_multiplier()
//    (= damageReceivedMultiplier / 100). Cả hai tự trả 1 khi game.IsOnline.
//    Đây là hệ Assist Mode có sẵn của game — điểm móc sạch nhất.
//  * Vàng: game::add_hubGold(int) = PlayerStateArray[0].hubGold += value
//    (field int). Tiền meta + CO_* qua PlayerState::set_adventureKey.
//  * Tuyệt kỹ (special/star move) tốn Mana qua chr_stat_condition
//    (statName "Mana", lowerStatOnSuccess) và dùng starCount
//    (PlayerState.starCount / Character.StarCount). TrainingConfig có
//    infiniteSpecial + infiniteStars; GameState.trainingInfiniteSpecial.
//  * game::IsGodMode hardcode `=> false`, chỉ dùng 1 chỗ; HasInfiniteLife
//    trả false với player. Bất tử phải đi qua Character.minimumLife,
//    invincibleTimer / ultraInvincibleTimer, hoặc set Life = MaxLife liên tục.
//  * Lưu ý: get_player_damage_taken_multiplier() kẹp tối thiểu Fix(1,10)
//    (= 0.1) — đường tính đó không xuống dưới 10% được; còn đường
//    get_damage_multiplier (AssistMode) thì damageReceivedMultiplier = 0
//    cho ra 0. Hai đường khác nhau, menu báo rõ.
//  * Save: Library/Absolum_SaveGame_Steam/Save.bin (serializer nhị phân
//    riêng reflection.bin_deserialize) + Config.txt (text, simple_serializer).
//
// GIỚI HẠN ĐÃ XÁC MINH — ĐỌC KỸ TRƯỚC KHI TEST LIVE:
//  * Binary `Absolum` KHÔNG export bất kỳ symbol mono_* nào (kiểm bằng lief:
//    715 exported symbol, 0 mono_*; symtab 1871 symbol, 0 mono_*; chỉ có 8
//    hàm xamarin_* chung chung). Mono link tĩnh và đã strip.
//  * Vì vậy dlsym(RTLD_DEFAULT, "mono_runtime_invoke") DỰ KIẾN THẤT BẠI trên
//    bản này. Code dưới đây vẫn resolve bằng dlsym trước (đúng cách làm của
//    DSSlasherMod với il2cpp_*): nếu một bản game/runtime khác có export thì
//    Engine A chạy ngay; nếu không, menu báo "Mono: KHONG TIM THAY" và tweak
//    chuyển sang chế độ Dump Save để huynh gửi Save.bin về cho v1.1
//    (viết patcher save đúng format / tìm offset AOT bằng dữ liệu live).
//  * Binary có chứa code interpreter của Mono (--full-aot-interp, interp.c),
//    nhưng chưa xác minh được interpreter có bật lúc chạy không, và các hàm
//    game chính gần như chắc chắn đã AOT nên patch IL trong dll KHÔNG phải
//    hướng đi của v1.
//  * CHƯA BIÊN DỊCH, CHƯA TEST LIVE. Build bằng GitHub Actions (xem
//    build-dylib.yml) rồi tiêm bằng inject.sh / Esign như DSSlasherMod.
//    Mọi chức năng đều kiểm tra NULL trước khi gọi, không crash khi
//    Instance chưa có (huynh chưa vào màn chơi) — menu báo rõ.
//  * Chỉ chơi đơn / offline. Các hàm get_*_multiplier tự trả 1 khi online.
//
// Cách hoạt động:
//  * Dylib tiêm bằng LC_LOAD_DYLIB, KHÔNG cần jailbreak, KHÔNG dùng Substrate.
//  * Constructor chỉ đặt lịch thử resolve Mono (retry 2s/lần, tối đa ~30s,
//    vì Xamarin init sau khi dylib load), rồi tạo nút nổi trên UIWindow riêng.
//  * Mặc định KHÔNG tự áp mod khi mở game. Công tắc BẬT/TẮT từng tính năng,
//    nút "Áp dụng tất cả", công tắc "Tự áp lại mỗi 2s" mặc định TẮT.
//    Đóng menu sẽ tự ẩn nút nổi; chạm 3 ngón tay 3 lần để hiện lại
//    (giống DSSlasherMod v4).
//
// Build trên macOS (xem build.sh):
//   clang++ -arch arm64 -arch arm64e -isysroot $(xcrun --sdk iphoneos --show-sdk-path)
//           -miphoneos-version-min=15.0 -dynamiclib -fobjc-arc
//           -framework UIKit -framework Foundation -framework CoreGraphics
//           -install_name @executable_path/Frameworks/AbsolumMod.dylib
//           -o AbsolumMod.dylib AbsolumMod.mm

#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <dlfcn.h>
#import <dispatch/dispatch.h>
#import <string.h>
#import <stdint.h>
#import <limits.h>

// ===========================================================================
// Mono embedding API tối thiểu, khai báo bằng con trỏ void* để không cần
// header mono. Resolve bằng dlsym(RTLD_DEFAULT, ...) lúc chạy.
// ===========================================================================
typedef void MonoDomain;
typedef void MonoAssembly;
typedef void MonoImage;
typedef void MonoClass;
typedef void MonoObject;
typedef void MonoString;
typedef void MonoMethod;
typedef void MonoField;
typedef void MonoArray;
typedef void MonoMethodDesc;

typedef MonoDomain*   (*FnGetRootDomain)(void);
typedef MonoDomain*   (*FnDomainGet)(void);
typedef void*         (*FnThreadAttach)(MonoDomain*);
typedef MonoAssembly* (*FnDomainAssemblyOpen)(MonoDomain*, const char*);
typedef MonoAssembly* (*FnAssemblyOpen)(const char*, void*);
typedef MonoImage*    (*FnAssemblyGetImage)(MonoAssembly*);
typedef MonoClass*    (*FnClassFromName)(MonoImage*, const char*, const char*);
typedef MonoMethod*   (*FnClassGetMethodFromName)(MonoClass*, const char*, int);
typedef MonoMethod*   (*FnMethodDescSearchInClass)(MonoMethodDesc*, MonoClass*);
typedef MonoMethodDesc* (*FnMethodDescNew)(const char*, int);
typedef void          (*FnMethodDescFree)(MonoMethodDesc*);
typedef MonoObject*   (*FnRuntimeInvoke)(MonoMethod*, void*, void**, MonoObject**);
typedef MonoString*   (*FnStringNew)(MonoDomain*, const char*);
typedef MonoField*    (*FnClassGetFieldFromName)(MonoClass*, const char*);
typedef void          (*FnFieldGetValue)(MonoObject*, MonoField*, void*);
typedef void          (*FnFieldSetValue)(MonoObject*, MonoField*, void*);
typedef void          (*FnFieldStaticGetValue)(MonoField*, void*);
typedef MonoObject*   (*FnValueBox)(MonoDomain*, MonoClass*, void*);
typedef void*         (*FnObjectUnbox)(MonoObject*);
typedef uint32_t      (*FnArrayLength)(MonoArray*);

static FnGetRootDomain       pGetRootDomain = NULL;
static FnDomainGet           pDomainGet = NULL;
static FnThreadAttach        pThreadAttach = NULL;
static FnDomainAssemblyOpen  pDomainAssemblyOpen = NULL;
static FnAssemblyGetImage    pAssemblyGetImage = NULL;
static FnClassFromName       pClassFromName = NULL;
static FnClassGetMethodFromName pClassGetMethodFromName = NULL;
static FnMethodDescSearchInClass pMethodDescSearchInClass = NULL;
static FnMethodDescNew       pMethodDescNew = NULL;
static FnMethodDescFree      pMethodDescFree = NULL;
static FnRuntimeInvoke       pRuntimeInvoke = NULL;
static FnStringNew           pStringNew = NULL;
static FnClassGetFieldFromName pClassGetFieldFromName = NULL;
static FnFieldGetValue       pFieldGetValue = NULL;
static FnFieldSetValue       pFieldSetValue = NULL;
static FnFieldStaticGetValue pFieldStaticGetValue = NULL;
static FnValueBox            pValueBox = NULL;
static FnObjectUnbox         pObjectUnbox = NULL;
static FnArrayLength         pArrayLength = NULL;

static MonoDomain* gDomain = NULL;
static MonoImage*  gImage = NULL;   // image của assembly Absolum
static BOOL        gMonoReady = NO;
static NSString*   gMonoStatus = @"Mono: chua probe";

// Fix: struct 1 field int raw, thang 65536 (FRACTION_RANGE trong IL).
static const int kFixScale = 65536;
static int FixRawFromDouble(double v) { return (int)(v * kFixScale); }

// --- log: NSLog + giữ 3 dòng cuối cho menu -------------------------------
static NSMutableArray<NSString*>* gLogLines = nil;
static void AMLog(NSString* fmt, ...) {
    va_list ap; va_start(ap, fmt);
    NSString* s = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    NSLog(@"[AbsolumMod] %@", s);
    if (!gLogLines) gLogLines = [NSMutableArray array];
    @synchronized (gLogLines) {
        [gLogLines addObject:s];
        while (gLogLines.count > 3) [gLogLines removeObjectAtIndex:0];
    }
}
static NSString* AMLogText(void) {
    @synchronized (gLogLines) {
        return gLogLines.count ? [gLogLines componentsJoinedByString:@"\n"] : @"(chua co log)";
    }
}

// --- resolve Mono ----------------------------------------------------------
static BOOL AMResolveMono(void) {
    if (gMonoReady) return YES;
    pGetRootDomain = (FnGetRootDomain)dlsym(RTLD_DEFAULT, "mono_get_root_domain");
    pDomainGet = (FnDomainGet)dlsym(RTLD_DEFAULT, "mono_domain_get");
    pThreadAttach = (FnThreadAttach)dlsym(RTLD_DEFAULT, "mono_thread_attach");
    pDomainAssemblyOpen = (FnDomainAssemblyOpen)dlsym(RTLD_DEFAULT, "mono_domain_assembly_open");
    pAssemblyGetImage = (FnAssemblyGetImage)dlsym(RTLD_DEFAULT, "mono_assembly_get_image");
    pClassFromName = (FnClassFromName)dlsym(RTLD_DEFAULT, "mono_class_from_name");
    pClassGetMethodFromName = (FnClassGetMethodFromName)dlsym(RTLD_DEFAULT, "mono_class_get_method_from_name");
    pMethodDescSearchInClass = (FnMethodDescSearchInClass)dlsym(RTLD_DEFAULT, "mono_method_desc_search_in_class");
    pMethodDescNew = (FnMethodDescNew)dlsym(RTLD_DEFAULT, "mono_method_desc_new");
    pMethodDescFree = (FnMethodDescFree)dlsym(RTLD_DEFAULT, "mono_method_desc_free");
    pRuntimeInvoke = (FnRuntimeInvoke)dlsym(RTLD_DEFAULT, "mono_runtime_invoke");
    pStringNew = (FnStringNew)dlsym(RTLD_DEFAULT, "mono_string_new");
    pClassGetFieldFromName = (FnClassGetFieldFromName)dlsym(RTLD_DEFAULT, "mono_class_get_field_from_name");
    pFieldGetValue = (FnFieldGetValue)dlsym(RTLD_DEFAULT, "mono_field_get_value");
    pFieldSetValue = (FnFieldSetValue)dlsym(RTLD_DEFAULT, "mono_field_set_value");
    pFieldStaticGetValue = (FnFieldStaticGetValue)dlsym(RTLD_DEFAULT, "mono_field_static_get_value");
    pValueBox = (FnValueBox)dlsym(RTLD_DEFAULT, "mono_value_box");
    pObjectUnbox = (FnObjectUnbox)dlsym(RTLD_DEFAULT, "mono_object_unbox");
    pArrayLength = (FnArrayLength)dlsym(RTLD_DEFAULT, "mono_array_length");
    // mono_array_get là macro/inline trong header, không có symbol riêng.
    // Lấy phần tử mảng bằng mono_array_addr_with_size (xem AMArrayGetObj).

    if (!pGetRootDomain && !pDomainGet) {
        gMonoStatus = @"Mono: KHONG TIM THAY (binary strip symbol, da xac minh offline)";
        AMLog(@"%@", gMonoStatus);
        return NO;
    }
    if (!pRuntimeInvoke || !pClassFromName || !pDomainAssemblyOpen) {
        gMonoStatus = @"Mono: thieu ham bat buoc (runtime_invoke/class_from_name)";
        AMLog(@"%@", gMonoStatus);
        return NO;
    }
    gDomain = pGetRootDomain ? pGetRootDomain() : pDomainGet();
    if (!gDomain) { gMonoStatus = @"Mono: khong lay duoc domain"; return NO; }
    if (pThreadAttach) pThreadAttach(gDomain);
    MonoAssembly* asm_ = pDomainAssemblyOpen(gDomain, "Absolum");
    if (!asm_) {
        // Thử tên file đầy đủ (một số bản runtime đăng ký kèm .dll).
        FnAssemblyOpen pAssemblyOpen = (FnAssemblyOpen)dlsym(RTLD_DEFAULT, "mono_assembly_open");
        if (pAssemblyOpen) asm_ = pAssemblyOpen("Absolum.dll", NULL);
    }
    if (!asm_) { gMonoStatus = @"Mono: khong mo duoc assembly Absolum"; return NO; }
    gImage = pAssemblyGetImage(asm_);
    if (!gImage) { gMonoStatus = @"Mono: khong lay duoc image Absolum"; return NO; }
    gMonoReady = YES;
    gMonoStatus = @"Mono: SAN SANG (resolve duoc)";
    AMLog(@"%@", gMonoStatus);
    return YES;
}

// --- helper gọi managed ----------------------------------------------------
static MonoClass* AMClass(const char* ns, const char* name) {
    if (!gMonoReady) return NULL;
    return pClassFromName(gImage, ns, name);
}
static MonoMethod* AMMethod(MonoClass* klass, const char* name, int argc) {
    if (!klass || !pClassGetMethodFromName) return NULL;
    return pClassGetMethodFromName(klass, name, argc);
}
static MonoObject* AMInvoke(MonoMethod* m, void* obj, void** args) {
    if (!m || !pRuntimeInvoke) return NULL;
    MonoObject* exc = NULL;
    MonoObject* ret = pRuntimeInvoke(m, obj, args, &exc);
    if (exc) { AMLog(@"runtime_invoke co exception"); return NULL; }
    return ret;
}
// Lưu ý về cách truyền Fix cho mono_runtime_invoke: Fix là value type
// (struct 1 int raw) nên tham số truyền bằng con trỏ tới dữ liệu raw
// (int*), KHÔNG phải con trỏ tới object đã box. Chỉ giá trị TRẢ VỀ mới
// là boxed object và cần unbox.
static int AMUnboxFix(MonoObject* boxed) {
    if (!boxed || !pObjectUnbox) return 0;
    int* p = (int*)pObjectUnbox(boxed);
    return p ? *p : 0;
}
// Đọc phần tử mảng object: dùng mono_array_addr_with_size nếu có, nếu không
// dùng layout MonoArray (header 16 byte + length 4/8 byte rồi tới data con
// trỏ). Chỉ dùng khi đã resolve được hàm addr_with_size; nếu không có thì
// trả NULL chứ không đoán layout mù.
typedef void* (*FnArrayAddrWithSize)(MonoArray*, int, uint32_t);
static MonoObject* AMArrayGetObj(MonoArray* arr, uint32_t idx) {
    if (!arr) return NULL;
    static FnArrayAddrWithSize pAddr = NULL;
    static BOOL tried = NO;
    if (!tried) {
        tried = YES;
        pAddr = (FnArrayAddrWithSize)dlsym(RTLD_DEFAULT, "mono_array_addr_with_size");
    }
    if (!pAddr) return NULL;
    void** slot = (void**)pAddr(arr, (int)sizeof(void*), idx);
    return slot ? (MonoObject*)*slot : NULL;
}
static uint32_t AMArrayLen(MonoArray* arr) {
    if (!arr || !pArrayLength) return 0;
    return pArrayLength(arr);
}
static BOOL AMSetIntField(MonoObject* obj, MonoClass* klass, const char* field, int v) {
    if (!obj || !klass || !pClassGetFieldFromName || !pFieldSetValue) return NO;
    MonoField* f = pClassGetFieldFromName(klass, field);
    if (!f) return NO;
    pFieldSetValue(obj, f, &v);
    return YES;
}
static BOOL AMSetBoolField(MonoObject* obj, MonoClass* klass, const char* field, BOOL v) {
    if (!obj || !klass || !pClassGetFieldFromName || !pFieldSetValue) return NO;
    MonoField* f = pClassGetFieldFromName(klass, field);
    if (!f) return NO;
    uint8_t b = v ? 1 : 0;
    pFieldSetValue(obj, f, &b);
    return YES;
}
static BOOL AMSetFixField(MonoObject* obj, MonoClass* klass, const char* field, int raw) {
    if (!obj || !klass || !pClassGetFieldFromName || !pFieldSetValue) return NO;
    MonoField* f = pClassGetFieldFromName(klass, field);
    if (!f) return NO;
    pFieldSetValue(obj, f, &raw);
    return YES;
}
static BOOL AMGetIntField(MonoObject* obj, MonoClass* klass, const char* field, int* out) {
    if (!obj || !klass || !pClassGetFieldFromName || !pFieldGetValue || !out) return NO;
    MonoField* f = pClassGetFieldFromName(klass, field);
    if (!f) return NO;
    pFieldGetValue(obj, f, out);
    return YES;
}
static MonoObject* AMGetObjField(MonoObject* obj, MonoClass* klass, const char* field) {
    if (!obj || !klass || !pClassGetFieldFromName || !pFieldGetValue) return NULL;
    MonoField* f = pClassGetFieldFromName(klass, field);
    if (!f) return NULL;
    MonoObject* v = NULL;
    pFieldGetValue(obj, f, &v);
    return v;
}

// ===========================================================================
// Truy cập object game (tên thật trong Absolum.dll, xem ANALYSIS.md)
// ===========================================================================
static MonoClass* AMGameClass(void) {
    return AMClass("GuardCrushGames.TheGame", "game");
}
static MonoObject* AMPlayerCharacter(void) {
    MonoClass* g = AMGameClass();
    if (!g) return NULL;
    MonoMethod* m = AMMethod(g, "get_character_by_player_id", 1);
    if (!m) { AMLog(@"khong tim thay game.get_character_by_player_id"); return NULL; }
    int pid = 0;
    void* args[] = { &pid };
    return AMInvoke(m, NULL, args); // static
}
static MonoObject* AMPlayerState(void) {
    MonoClass* g = AMGameClass();
    if (!g) return NULL;
    MonoMethod* m = AMMethod(g, "get_PlayerStateArray", 0);
    if (!m) { AMLog(@"khong tim thay game.get_PlayerStateArray"); return NULL; }
    MonoObject* arrObj = AMInvoke(m, NULL, NULL);
    if (!arrObj) return NULL;
    if (AMArrayLen((MonoArray*)arrObj) < 1) return NULL;
    return AMArrayGetObj((MonoArray*)arrObj, 0);
}
static MonoObject* AMGameMain(void) {
    // game.main: thử getter get_main rồi field static main.
    MonoClass* g = AMGameClass();
    if (!g) return NULL;
    MonoMethod* m = AMMethod(g, "get_main", 0);
    if (m) {
        MonoObject* v = AMInvoke(m, NULL, NULL);
        if (v) return v;
    }
    if (pClassGetFieldFromName && pFieldStaticGetValue) {
        MonoField* f = pClassGetFieldFromName(g, "main");
        if (f) {
            MonoObject* v = NULL;
            pFieldStaticGetValue(f, &v);
            return v;
        }
    }
    return NULL;
}
static MonoObject* AMSaveSlot(void) {
    // main.saveGame.get_slot().AssistModeModifier[i]
    MonoObject* mainObj = AMGameMain();
    if (!mainObj) { AMLog(@"khong lay duoc game.main"); return NULL; }
    MonoClass* gameKlass = AMGameClass();
    MonoObject* saveGame = AMGetObjField(mainObj, gameKlass, "saveGame");
    if (!saveGame) { AMLog(@"khong lay duoc main.saveGame"); return NULL; }
    MonoClass* saveKlass = AMClass("GuardCrushGames.TheGame", "SaveGame");
    if (!saveKlass) return NULL;
    MonoMethod* m = AMMethod(saveKlass, "get_slot", 0);
    if (!m) { AMLog(@"khong tim thay SaveGame.get_slot"); return NULL; }
    return AMInvoke(m, saveGame, NULL);
}

// ===========================================================================
// 5 TÍNH NĂNG — mỗi hàm trả về mô tả kết quả để hiện lên menu.
// Mọi hàm đều trả về chuỗi mô tả thay vì crash khi thiếu object/method.
// ===========================================================================
static BOOL gGodOn = NO, gManaOn = NO, gSpecialOn = NO, gAutoOn = NO;
static double gDamageMult = 5.0; // mặc định dame x5
static NSTimer* gAutoTimer = nil;

// 1) BẤT TỬ: Life = MaxLife, invincibleTimer/ultraInvincibleTimer lớn,
//    minimumLife = MaxLife (sàn máu trong Body::life_substract).
static NSString* AMApplyGod(void) {
    if (!gMonoReady) return @"Mono chua san sang — bat tu chua ap duoc";
    MonoObject* ch = AMPlayerCharacter();
    if (!ch) return @"Chua vao man choi (Character nil) — vao game roi bam lai";
    MonoClass* bodyKlass = AMClass("GuardCrushGames.TheGame", "Body");
    MonoClass* charKlass = AMClass("GuardCrushGames.TheGame", "Character");
    if (!bodyKlass || !charKlass) return @"Khong tim thay class Body/Character";
    MonoMethod* getMaxLife = AMMethod(bodyKlass, "get_MaxLife", 0);
    MonoMethod* setLife = AMMethod(bodyKlass, "set_Life", 1);
    int maxRaw = 0;
    if (getMaxLife) {
        MonoObject* boxed = AMInvoke(getMaxLife, ch, NULL);
        maxRaw = AMUnboxFix(boxed);
    }
    if (maxRaw <= 0) maxRaw = FixRawFromDouble(100.0); // fallback nếu đọc MaxLife lỗi
    if (setLife) {
        // Fix là value type: truyền con trỏ tới raw int, không phải boxed object.
        void* args[] = { &maxRaw };
        AMInvoke(setLife, ch, args);
    }
    AMSetFixField(ch, charKlass, "minimumLife", maxRaw);
    AMSetIntField(ch, charKlass, "invincibleTimer", 60000);
    AMSetIntField(ch, charKlass, "ultraInvincibleTimer", 60000);
    // Damage nhận vào về 0 qua AssistMode (xem AMApplyDamage).
    NSString* r = [NSString stringWithFormat:@"Bat tu: Life=MaxLife (raw %d), invincibleTimer=60000", maxRaw];
    AMLog(@"%@", r);
    return r;
}

// Lấy AssistModeModifier[playerId] từ save slot. Trả NULL + log nếu thiếu.
static MonoObject* AMAssistModifierForPlayer(int playerId) {
    MonoObject* slot = AMSaveSlot();
    if (!slot) return NULL;
    MonoClass* slotKlass = NULL;
    // Slot là nested type trong SaveGame; lấy class của object qua method:
    // thử property AssistModeModifier trên chính SaveGame trước (một số bản
    // để AssistModeModifier ở SaveGame, slot chỉ là wrapper). Ưu tiên slot.
    // Vì không có mono_object_get_class resolve sẵn, thử dlsym thêm:
    typedef void* (*FnObjectGetClass)(MonoObject*);
    static FnObjectGetClass pObjGetClass = NULL;
    static BOOL tried = NO;
    if (!tried) {
        tried = YES;
        pObjGetClass = (FnObjectGetClass)dlsym(RTLD_DEFAULT, "mono_object_get_class");
    }
    if (pObjGetClass) slotKlass = (MonoClass*)pObjGetClass(slot);
    if (!slotKlass) {
        // Fallback: slot là SaveGame.AdventureSaveSlot (IL: get_slot() trả
        // AdventureSaveSlot; AssistModeModifier nằm ở class này).
        slotKlass = AMClass("GuardCrushGames.TheGame", "SaveGame+AdventureSaveSlot");
    }
    if (!slotKlass) return NULL;
    MonoMethod* getAM = AMMethod(slotKlass, "get_AssistModeModifier", 0);
    MonoObject* arrObj = NULL;
    if (getAM) {
        arrObj = AMInvoke(getAM, slot, NULL);
    } else {
        arrObj = AMGetObjField(slot, slotKlass, "assistModeModifier");
    }
    if (!arrObj) { AMLog(@"khong lay duoc AssistModeModifier[]"); return NULL; }
    if ((int)AMArrayLen((MonoArray*)arrObj) <= playerId) return NULL;
    return AMArrayGetObj((MonoArray*)arrObj, (uint32_t)playerId);
}

// 2) TĂNG SÁT THƯƠNG: AssistModeModifier.damageBonusMultiplier = 100 * N,
//    damageReceivedMultiplier = 0 khi bật bất tử, 100 khi tắt.
static NSString* AMApplyDamage(void) {
    if (!gMonoReady) return @"Mono chua san sang — dame chua ap duoc";
    MonoObject* mod = AMAssistModifierForPlayer(0);
    if (!mod) return @"Khong lay duoc AssistModeModifier — vao man choi roi bam lai";
    MonoClass* modKlass = AMClass("GuardCrushGames.TheGame", "Configuration+AssistModeModifier");
    if (!modKlass) modKlass = AMClass("", "AssistModeModifier");
    if (!modKlass) return @"Khong tim thay class AssistModeModifier";
    int bonus = (int)(gDamageMult * 100.0);
    int recv = gGodOn ? 0 : 100;
    BOOL ok1 = AMSetIntField(mod, modKlass, "damageBonusMultiplier", bonus);
    BOOL ok2 = AMSetIntField(mod, modKlass, "damageReceivedMultiplier", recv);
    NSString* r = (ok1 && ok2)
        ? [NSString stringWithFormat:@"Dame x%.0f (bonus %d), nhan dame %d%%", gDamageMult, bonus, recv]
        : @"Ghi AssistModeModifier THAT BAI (field khong khop)";
    AMLog(@"%@", r);
    return r;
}

// 3) MANA VÔ HẠN: Mana = MaxMana + thử set key Perma.CO_ManaGain = 10000
//    (CO_Mana_Gain = key/100 → hồi mana x100). Special tốn Mana nên mana đầy
//    cũng là nền cho tuyệt kỹ xài liên tục.
static NSString* AMApplyMana(void) {
    if (!gMonoReady) return @"Mono chua san sang — mana chua ap duoc";
    MonoObject* ch = AMPlayerCharacter();
    if (!ch) return @"Chua vao man choi (Character nil) — vao game roi bam lai";
    MonoClass* bodyKlass = AMClass("GuardCrushGames.TheGame", "Body");
    if (!bodyKlass) return @"Khong tim thay class Body";
    MonoMethod* getMaxMana = AMMethod(bodyKlass, "get_MaxMana", 0);
    MonoMethod* setMana = AMMethod(bodyKlass, "set_Mana", 1);
    int maxRaw = 0;
    if (getMaxMana) maxRaw = AMUnboxFix(AMInvoke(getMaxMana, ch, NULL));
    if (maxRaw <= 0) maxRaw = FixRawFromDouble(10.0);
    if (setMana) {
        // Fix là value type: truyền con trỏ tới raw int, không phải boxed object.
        void* args[] = { &maxRaw };
        AMInvoke(setMana, ch, args);
    }
    // Thử set adventure key Perma.CO_ManaGain (best-effort, có thể fail).
    NSString* keyNote = @"CO_ManaGain: chua set (can method desc)";
    MonoObject* ps = AMPlayerState();
    if (ps && pStringNew && pMethodDescNew && pMethodDescSearchInClass) {
        MonoClass* psKlass = AMClass("GuardCrushGames.TheGame", "PlayerState");
        MonoMethodDesc* desc = pMethodDescNew(
            "GuardCrushGames.TheGame.PlayerState:set_adventureKey(string,GuardCrushGames.CommonLib.Fix,GuardCrushGames.TheGame.AdventureKeyTypeEnum)", 0);
        MonoMethod* m = desc ? pMethodDescSearchInClass(desc, psKlass) : NULL;
        if (desc && pMethodDescFree) pMethodDescFree(desc);
        if (!m) m = AMMethod(psKlass, "set_adventureKey", 3);
        if (m) {
            MonoString* key = pStringNew(gDomain, "Perma.CO_ManaGain");
            // Giá trị key CO_ManaGain trong game là Fix; hàm get chia cho 100.
            // Đặt Fix raw = 10000 * 65536 tương đương x100. Fix truyền bằng
            // con trỏ tới raw int. Nếu kiểu không khớp, invoke sẽ exception
            // và AMInvoke trả NULL — chỉ mất nhánh này.
            int fixRaw = FixRawFromDouble(10000.0);
            int enumUnlisted = 0;
            void* args[] = { &key, &fixRaw, &enumUnlisted };
            AMInvoke(m, ps, args);
            keyNote = @"CO_ManaGain: da goi set_adventureKey (can kiem chung live)";
        }
    }
    NSString* r = [NSString stringWithFormat:@"Mana = MaxMana (raw %d). %@", maxRaw, keyNote];
    AMLog(@"%@", r);
    return r;
}

// 4) VÔ HẠN TIỀN: cộng hubGold. Nút bấm cộng 999.999 một lần; chế độ tự
//    động (khi gAutoOn) bù lại nếu hubGold tụt dưới 999.999.
//    Lưu ý: đây là hubGold (tiền meta giữa các run). Tiền rơi trong run
//    (LootItemGold.goldMultiplier) là từng món rơi, không có hệ số toàn cục
//    duy nhất trong IL nên v1 không nhân nó.
static NSString* AMApplyMoney(void) {
    if (!gMonoReady) return @"Mono chua san sang — tien chua ap duoc";
    MonoClass* g = AMGameClass();
    if (!g) return @"Khong tim thay class game";
    MonoMethod* m = AMMethod(g, "add_hubGold", 1);
    if (!m) return @"Khong tim thay game.add_hubGold";
    int add = 999999;
    void* args[] = { &add };
    AMInvoke(m, NULL, args);
    NSString* r = @"Da cong 999.999 hubGold (game.add_hubGold)";
    AMLog(@"%@", r);
    return r;
}
static int AMReadHubGold(void) {
    MonoObject* ps = AMPlayerState();
    if (!ps) return -1;
    MonoClass* psKlass = AMClass("GuardCrushGames.TheGame", "PlayerState");
    int v = -1;
    if (!AMGetIntField(ps, psKlass, "hubGold", &v)) return -1;
    return v;
}

// 5) TUYỆT KỸ VÔ HẠN (dùng không mất lượt): special tốn Mana (đã lo bằng
//    mana đầy) + starCount đặt 999 + bật cờ infiniteSpecial/infiniteStars
//    của TrainingConfig và GameState.trainingInfiniteSpecial (best-effort;
//    hai cờ sau chủ yếu cho chế độ Training, ghi rõ trong README).
static NSString* AMApplySpecial(void) {
    if (!gMonoReady) return @"Mono chua san sang — tuyet ky chua ap duoc";
    MonoObject* ps = AMPlayerState();
    MonoObject* ch = AMPlayerCharacter();
    if (!ps && !ch) return @"Chua vao man choi — vao game roi bam lai";
    NSMutableArray<NSString*>* notes = [NSMutableArray array];
    if (ps) {
        MonoClass* psKlass = AMClass("GuardCrushGames.TheGame", "PlayerState");
        if (AMSetIntField(ps, psKlass, "starCount", 999)) [notes addObject:@"starCount=999"];
        MonoObject* tc = AMGetObjField(ps, psKlass, "trainingConfig");
        if (tc) {
            MonoClass* tcKlass = AMClass("GuardCrushGames.TheGame", "Configuration+TrainingConfig");
            if (!tcKlass) tcKlass = AMClass("", "TrainingConfig");
            if (tcKlass) {
                if (AMSetBoolField(tc, tcKlass, "infiniteSpecial", YES)) [notes addObject:@"TrainingConfig.infiniteSpecial=YES"];
                if (AMSetBoolField(tc, tcKlass, "infiniteStars", YES)) [notes addObject:@"TrainingConfig.infiniteStars=YES"];
            }
        }
    }
    if (ch) {
        MonoClass* charKlass = AMClass("GuardCrushGames.TheGame", "Character");
        MonoMethod* setStar = AMMethod(charKlass, "set_StarCount", 1);
        if (setStar) {
            int v = 999;
            void* args[] = { &v };
            AMInvoke(setStar, ch, args);
            [notes addObject:@"Character.StarCount=999"];
        }
    }
    // GameState.trainingInfiniteSpecial (best-effort qua game.state).
    MonoClass* g = AMGameClass();
    if (g) {
        MonoMethod* getState = AMMethod(g, "get_state", 0);
        MonoObject* st = getState ? AMInvoke(getState, NULL, NULL) : NULL;
        if (st) {
            MonoClass* gsKlass = AMClass("GuardCrushGames.TheGame", "GameState");
            if (gsKlass && AMSetBoolField(st, gsKlass, "trainingInfiniteSpecial", YES))
                [notes addObject:@"GameState.trainingInfiniteSpecial=YES"];
        }
    }
    [notes addObject:@"(special ton Mana — bat them Mana vo han de xai lien tuc)"];
    NSString* r = [NSString stringWithFormat:@"Tuyet ky: %@", [notes componentsJoinedByString:@", "]];
    AMLog(@"%@", r);
    return r;
}

static NSString* AMApplyAll(void) {
    if (!gMonoReady) return @"Mono chua san sang — hay bam 'Dump Save' de lay du lieu cho v1.1";
    NSMutableArray<NSString*>* rs = [NSMutableArray array];
    if (gGodOn) [rs addObject:AMApplyGod()];
    [rs addObject:AMApplyDamage()];
    if (gManaOn) [rs addObject:AMApplyMana()];
    if (gSpecialOn) [rs addObject:AMApplySpecial()];
    [rs addObject:AMApplyMoney()];
    return [rs componentsJoinedByString:@"\n"];
}

// ===========================================================================
// DUMP SAVE — chế độ fallback khi Mono không resolve được (đã xác minh
// offline là trường hợp dự kiến trên bản này). Copy Save.bin + Config.txt
// từ Library/Absolum_SaveGame_Steam/ ra Documents/AbsolumMod/ kèm file
// probe log, để huynh xuất ra (Files app / iTunes) gửi lại cho v1.1.
// Đường dẫn thật trong IL: platform::get_save_file_path():
//   Path.Combine(Environment.GetFolderPath(ApplicationData),
//                "Absolum_SaveGame_Steam") + fileName,
// với fileName "Save.bin" / "Config.txt" / "*.savebackup.bin".
// ===========================================================================
static NSString* AMDumpSave(void) {
    NSFileManager* fm = [NSFileManager defaultManager];
    NSArray* libPaths = NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES);
    NSArray* docPaths = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
    if (!libPaths.count || !docPaths.count) return @"Khong lay duoc Library/Documents";
    NSString* saveDir = [[libPaths[0] stringByAppendingPathComponent:@"Absolum_SaveGame_Steam"] stringByStandardizingPath];
    NSString* outDir = [docPaths[0] stringByAppendingPathComponent:@"AbsolumMod"];
    NSError* err = nil;
    [fm createDirectoryAtPath:outDir withIntermediateDirectories:YES attributes:nil error:&err];
    NSMutableArray<NSString*>* notes = [NSMutableArray array];
    for (NSString* name in @[@"Save.bin", @"Config.txt"]) {
        NSString* src = [saveDir stringByAppendingPathComponent:name];
        NSString* dst = [outDir stringByAppendingPathComponent:name];
        if ([fm fileExistsAtPath:src]) {
            [fm removeItemAtPath:dst error:nil];
            NSError* e2 = nil;
            if ([fm copyItemAtPath:src toPath:dst error:&e2]) {
                NSDictionary* at = [fm attributesOfItemAtPath:dst error:nil];
                [notes addObject:[NSString stringWithFormat:@"%@ (%@ byte)", name, at[NSFileSize]]];
            } else {
                [notes addObject:[NSString stringWithFormat:@"%@: copy LOI %@", name, e2.localizedDescription]];
            }
        } else {
            [notes addObject:[NSString stringWithFormat:@"%@: khong thay (game chua tao save?)", name]];
        }
    }
    // Backup file *.savebackup.bin nếu có.
    NSArray* backups = [fm contentsOfDirectoryAtPath:saveDir error:nil];
    for (NSString* f in backups) {
        if ([f hasSuffix:@".savebackup.bin"]) {
            NSString* dst = [outDir stringByAppendingPathComponent:f];
            [fm removeItemAtPath:dst error:nil];
            if ([fm copyItemAtPath:[saveDir stringByAppendingPathComponent:f] toPath:dst error:nil])
                [notes addObject:[NSString stringWithFormat:@"%@ (backup)", f]];
        }
    }
    NSString* probe = [NSString stringWithFormat:
        @"AbsolumMod probe\nMono: %@\nSave dir: %@\nOut dir: %@\n%@\nLog:\n%@\n",
        gMonoStatus, saveDir, outDir,
        [notes componentsJoinedByString:@"\n"], AMLogText()];
    [probe writeToFile:[outDir stringByAppendingPathComponent:@"AbsolumMod-probe.txt"]
            atomically:YES encoding:NSUTF8StringEncoding error:nil];
    [notes addObject:@"probe log: AbsolumMod-probe.txt"];
    NSString* r = [NSString stringWithFormat:@"Dump xong → Documents/AbsolumMod/:\n%@", [notes componentsJoinedByString:@"\n"]];
    AMLog(@"%@", r);
    return r;
}

// ===========================================================================
// GIAO DIỆN — nút nổi + menu (theo mẫu DSSlasherMod v4)
// ===========================================================================
static UIWindow* gFloatWindow = nil;
static UIButton* gFloatButton = nil;
static UIWindow* gMenuWindow = nil;
static UILabel* gStatusLabel = nil;
static UILabel* gDamageLabel = nil;
static int gMonoTries = 0;

static void AMRefreshStatus(void) {
    NSString* t = [NSString stringWithFormat:@"%@\nDame x%.0f | Tu ap lai: %@\n%@",
                   gMonoStatus, gDamageMult, gAutoOn ? @"BAT (2s)" : @"TAT", AMLogText()];
    dispatch_async(dispatch_get_main_queue(), ^{
        // Kiểm tra trong block (chạy trên main queue, cùng hàng đợi với
        // AMHideMenu nên không race với việc giải phóng label).
        if (gStatusLabel) gStatusLabel.text = t;
    });
}

static void AMAutoTick(void) {
    if (!gAutoOn) return;
    if (gGodOn) AMApplyGod();
    if (gManaOn) AMApplyMana();
    if (gSpecialOn) AMApplySpecial();
    // Bù tiền nếu tụt.
    int gold = AMReadHubGold();
    if (gold >= 0 && gold < 999999) {
        MonoClass* g = AMGameClass();
        MonoMethod* m = g ? AMMethod(g, "add_hubGold", 1) : NULL;
        if (m) {
            int add = 999999 - gold;
            void* args[] = { &add };
            AMInvoke(m, NULL, args);
            AMLog(@"Tu bu hubGold +%d", add);
        }
    }
    AMRefreshStatus();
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
    // Ẩn luôn nút nổi theo mẫu DSSlasherMod v4; chạm 3 ngón 3 lần để hiện lại.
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
    title.text = @"⚔️ AbsolumMod v1";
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
    UISwitch* godSw = [[UISwitch alloc] init];
    godSw.on = gGodOn;
    if (@available(iOS 14.0, *)) {
        [godSw addAction:[UIAction actionWithHandler:^(__kindof UIAction* a) {
            UISwitch* s = (UISwitch*)a.sender;
            gGodOn = s.isOn;
            if (gGodOn) AMApplyGod();
            AMRefreshStatus();
        }] forControlEvents:UIControlEventValueChanged];
    }
    AMRow(panel, y, @"🛡️ Bất tử", godSw); y += 42;

    UIStepper* dmgSt = [[UIStepper alloc] init];
    dmgSt.minimumValue = 1; dmgSt.maximumValue = 10; dmgSt.stepValue = 1; dmgSt.value = gDamageMult;
    gDamageLabel = [[UILabel alloc] initWithFrame:CGRectMake(12, y, 190, 34)];
    gDamageLabel.text = [NSString stringWithFormat:@"⚔️ Dame x%.0f", gDamageMult];
    gDamageLabel.font = [UIFont systemFontOfSize:15];
    [panel addSubview:gDamageLabel];
    dmgSt.frame = CGRectMake(210, y, 110, 34);
    [panel addSubview:dmgSt];
    if (@available(iOS 14.0, *)) {
        [dmgSt addAction:[UIAction actionWithHandler:^(__kindof UIAction* a) {
            UIStepper* s = (UIStepper*)a.sender;
            gDamageMult = s.value;
            gDamageLabel.text = [NSString stringWithFormat:@"⚔️ Dame x%.0f", gDamageMult];
            AMApplyDamage();
            AMRefreshStatus();
        }] forControlEvents:UIControlEventValueChanged];
    }
    y += 42;

    UISwitch* manaSw = [[UISwitch alloc] init];
    manaSw.on = gManaOn;
    if (@available(iOS 14.0, *)) {
        [manaSw addAction:[UIAction actionWithHandler:^(__kindof UIAction* a) {
            gManaOn = ((UISwitch*)a.sender).isOn;
            if (gManaOn) AMApplyMana();
            AMRefreshStatus();
        }] forControlEvents:UIControlEventValueChanged];
    }
    AMRow(panel, y, @"🔮 Mana vô hạn", manaSw); y += 42;

    UISwitch* spSw = [[UISwitch alloc] init];
    spSw.on = gSpecialOn;
    if (@available(iOS 14.0, *)) {
        [spSw addAction:[UIAction actionWithHandler:^(__kindof UIAction* a) {
            gSpecialOn = ((UISwitch*)a.sender).isOn;
            if (gSpecialOn) AMApplySpecial();
            AMRefreshStatus();
        }] forControlEvents:UIControlEventValueChanged];
    }
    AMRow(panel, y, @"🌟 Tuyệt kỹ vô hạn", spSw); y += 42;

    UISwitch* autoSw = [[UISwitch alloc] init];
    autoSw.on = gAutoOn;
    if (@available(iOS 14.0, *)) {
        [autoSw addAction:[UIAction actionWithHandler:^(__kindof UIAction* a) {
            gAutoOn = ((UISwitch*)a.sender).isOn;
            if (gAutoOn) AMStartAutoTimer(); else AMStopAutoTimer();
            AMRefreshStatus();
        }] forControlEvents:UIControlEventValueChanged];
    }
    AMRow(panel, y, @"🔁 Tự áp lại mỗi 2s", autoSw); y += 48;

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
    UIButton* applyBtn = makeBtn(@"✅ Áp dụng tất cả", y); y += 46;
    if (@available(iOS 14.0, *)) {
        [applyBtn addAction:[UIAction actionWithHandler:^(__kindof UIAction* a) {
            (void)a;
            NSString* r = AMApplyAll();
            AMLog(@"%@", r);
            AMRefreshStatus();
        }] forControlEvents:UIControlEventTouchUpInside];
    }
    UIButton* goldBtn = makeBtn(@"💰 Cộng 999.999 hubGold", y); y += 46;
    if (@available(iOS 14.0, *)) {
        [goldBtn addAction:[UIAction actionWithHandler:^(__kindof UIAction* a) {
            (void)a;
            AMApplyMoney();
            AMRefreshStatus();
        }] forControlEvents:UIControlEventTouchUpInside];
    }
    UIButton* dumpBtn = makeBtn(@"💾 Dump Save.bin / Config.txt", y); y += 46;
    if (@available(iOS 14.0, *)) {
        [dumpBtn addAction:[UIAction actionWithHandler:^(__kindof UIAction* a) {
            (void)a;
            AMLog(@"%@", AMDumpSave());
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
    // Kéo thả nút nổi (method am_drag: ở category UIButton (AMDrag) bên dưới).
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

// Target cho triple-tap (object riêng để tránh giữ UIWindow).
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

// Kéo thả nút nổi.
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
    // Thử resolve Mono mỗi 2s, tối đa 15 lần (~30s) vì Xamarin init sau dylib.
    NSTimer* probeTimer = [NSTimer scheduledTimerWithTimeInterval:2.0 repeats:YES block:^(NSTimer* t) {
        gMonoTries++;
        if (AMResolveMono() || gMonoTries >= 15) {
            [t invalidate];
            AMRefreshStatus();
        }
    }];
    (void)probeTimer;
    AMCreateFloatButton();
}

__attribute__((constructor))
static void AbsolumModInit(void) {
    NSLog(@"[AbsolumMod] loaded v1");
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        AMSetup();
    });
}
