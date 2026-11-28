// AbsolumSavePatch.hpp — patch lõi cho Save.bin (protobuf-net) của Absolum.
// Thuần C++17, không phụ thuộc Foundation => test được trên Linux.
// Cùng logic với patch_save.py nhưng: (1) THÊM field/key còn thiếu (protobuf-net
// bỏ field bằng default nên save mới có thể chưa có hubGold, CO_*...), (2) Gold/
// Life giữ trong khoảng int32 của Fix (raw = value*65536 phải < 2^31).
#pragma once
#include <cstdint>
#include <cmath>
#include <map>
#include <set>
#include <string>
#include <vector>

namespace asp {

typedef std::vector<uint8_t> Bytes;

// ===================== CẤU HÌNH — sửa tại đây rồi build lại =====================
struct Config {
    bool   godMode      = true;   // bất tử
    bool   damage       = true;   // tăng sát thương
    int    damageMult   = 10;     // hệ số sát thương (x10)
    bool   infMana      = true;   // mana vô hạn
    bool   money        = true;   // vô hạn tiền
    int    hubGold      = 999999; // tiền hub (int thường, an toàn)
    double runGold      = 30000;  // vàng trong run (Fix: tối đa 32767)
    int    moneyMult    = 100;    // hệ số tiền rơi (crystal) x100
    bool   infSpecial   = true;   // tuyệt kỹ vô hạn
    bool   unlockAll    = true;   // mở hết nhân vật
};

// ================================ bytes helpers ================================
struct Field { uint32_t num, wt; size_t start, end, vs, ve; uint64_t v; };

inline bool rdVar(const Bytes& b, size_t& p, size_t e, uint64_t& out) {
    out = 0; int sh = 0;
    while (p < e) {
        uint8_t c = b[p++];
        out |= (uint64_t)(c & 0x7F) << sh;
        if (!(c & 0x80)) return true;
        sh += 7;
        if (sh >= 70) return false;
    }
    return false;
}

inline bool parse(const Bytes& b, size_t s, size_t e, std::vector<Field>& o) {
    size_t p = s;
    while (p < e) {
        Field f{}; f.start = p;
        uint64_t tag;
        if (!rdVar(b, p, e, tag)) return false;
        f.num = (uint32_t)(tag >> 3); f.wt = (uint32_t)(tag & 7);
        if (f.num == 0) return false;
        if (f.wt == 0) { if (!rdVar(b, p, e, f.v)) return false; f.vs = p; f.ve = p; }
        else if (f.wt == 2) {
            uint64_t ln; if (!rdVar(b, p, e, ln)) return false;
            if (ln > e - p) return false;
            f.vs = p; p += (size_t)ln; f.ve = p;
        }
        else if (f.wt == 5) { if (e - p < 4) return false; f.vs = p; p += 4; f.ve = p; }
        else if (f.wt == 1) { if (e - p < 8) return false; f.vs = p; p += 8; f.ve = p; }
        else return false;
        f.end = p;
        o.push_back(f);
    }
    return p == e;
}

inline void putVar(Bytes& o, uint64_t n) {
    do { uint8_t c = n & 0x7F; n >>= 7; o.push_back(n ? (c | 0x80) : c); } while (n);
}
inline void putTag(Bytes& o, uint32_t num, uint32_t wt) { putVar(o, ((uint64_t)num << 3) | wt); }
inline void putVarField(Bytes& o, uint32_t num, int64_t v) { putTag(o, num, 0); putVar(o, (uint64_t)v); }
inline void putLenField(Bytes& o, uint32_t num, const Bytes& pl) {
    putTag(o, num, 2); putVar(o, pl.size()); o.insert(o.end(), pl.begin(), pl.end());
}
inline void putRaw(Bytes& o, const Bytes& src, const Field& f) {
    o.insert(o.end(), src.begin() + f.start, src.begin() + f.end);
}
inline Bytes slice(const Bytes& b, const Field& f) { return Bytes(b.begin() + f.vs, b.begin() + f.ve); }

inline int32_t clampFixRaw(double v) {
    double r = std::round(v * 65536.0);
    if (r > 2147483647.0) r = 2147483647.0;
    if (r < -2147483648.0) r = -2147483648.0;
    return (int32_t)r;
}
inline Bytes encEntry(const std::string& key, double value) {
    Bytes fix; putVarField(fix, 1, (int64_t)clampFixRaw(value));
    Bytes e;
    putTag(e, 1, 2); putVar(e, key.size()); e.insert(e.end(), key.begin(), key.end());
    putLenField(e, 2, fix);
    return e;
}

typedef std::map<std::string, double> FixMap;

// Dictionary<string,Fix>: đọc key của 1 entry
inline bool entryKey(const Bytes& e, std::string& key) {
    std::vector<Field> fs; if (!parse(e, 0, e.size(), fs)) return false;
    for (auto& f : fs) if (f.num == 1 && f.wt == 2) { key.assign(e.begin() + f.vs, e.begin() + f.ve); return true; }
    return false;
}

// ================================== patchers ==================================
struct Patcher {
    Config c;
    bool ok = true;

    FixMap statMap() const {           // PlayerState.baseStatOverride (tag 34)
        FixMap m;
        if (c.godMode)    { m["Life"] = 9999; m["Revive"] = 99; }
        if (c.infSpecial) { m["Ulti"] = 99; }
        if (c.money)      { m["Gold"] = c.runGold; }
        return m;
    }
    FixMap permMap() const {           // PlayerState.permanentKeysByName (tag 51)
        FixMap m;
        if (c.godMode)    { m["Perma.CO_DamageTaken"] = 0; m["Perma.CO_Heal"] = 10000; }
        if (c.damage)     { m["Perma.CO_NonRitualDamage"] = 100.0 * c.damageMult;
                            m["Perma.CO_RitualDamage"]    = 100.0 * c.damageMult; }
        if (c.infMana || c.infSpecial) { m["Perma.CO_ManaGain"] = 10000; }
        if (c.money)      { m["Perma.CO_CrystalDropped"] = 100.0 * c.moneyMult; m["Perma.CO_Shop_Prices"] = 1; }
        return m;
    }

    Bytes patchDictEntry(const Bytes& raw, const FixMap& m, std::set<std::string>& seen) {
        std::string key;
        if (entryKey(raw, key) && m.count(key)) { seen.insert(key); return encEntry(key, m.at(key)); }
        return raw;
    }

    Bytes patchAssist(const Bytes& raw) {
        std::vector<Field> fs; if (!parse(raw, 0, raw.size(), fs)) { ok = false; return raw; }
        bool s1 = false, s2 = false; Bytes o;
        for (auto& f : fs) {
            if (f.num == 1 && f.wt == 0 && c.damage) { putVarField(o, 1, 100LL * c.damageMult); s1 = true; }
            else if (f.num == 2 && f.wt == 0 && c.godMode) { putVarField(o, 2, 0); s2 = true; }
            else putRaw(o, raw, f);
        }
        if (c.damage && !s1) putVarField(o, 1, 100LL * c.damageMult);
        if (c.godMode && !s2) putVarField(o, 2, 0);
        return o;
    }

    Bytes patchTraining(const Bytes& raw) {
        std::vector<Field> fs; if (!parse(raw, 0, raw.size(), fs)) { ok = false; return raw; }
        bool seen = false; Bytes o;
        for (auto& f : fs) {
            if (f.num == 3 && f.wt == 0) { putVarField(o, 3, 1); seen = true; } else putRaw(o, raw, f);
        }
        if (!seen) putVarField(o, 3, 1);
        return o;
    }

    Bytes patchPlayer(const Bytes& raw) {
        std::vector<Field> fs; if (!parse(raw, 0, raw.size(), fs)) { ok = false; return raw; }
        FixMap stat = statMap(), perm = permMap();
        std::set<std::string> seenStat, seenPerm;
        bool gold = false, star = false, cont = false, train = false;
        Bytes o;
        for (auto& f : fs) {
            if (f.num == 40 && f.wt == 0 && c.money)      { putVarField(o, 40, c.hubGold); gold = true; }
            else if (f.num == 11 && f.wt == 0 && c.infSpecial) { putVarField(o, 11, 999); star = true; }
            else if (f.num == 2 && f.wt == 0 && c.godMode)  { putVarField(o, 2, 9); cont = true; }
            else if (f.num == 34 && f.wt == 2) putLenField(o, 34, patchDictEntry(slice(raw, f), stat, seenStat));
            else if (f.num == 51 && f.wt == 2) putLenField(o, 51, patchDictEntry(slice(raw, f), perm, seenPerm));
            else if (f.num == 55 && f.wt == 2 && c.infSpecial) { putLenField(o, 55, patchTraining(slice(raw, f))); train = true; }
            else putRaw(o, raw, f);
        }
        if (c.money && !gold) putVarField(o, 40, c.hubGold);
        if (c.infSpecial && !star) putVarField(o, 11, 999);
        if (c.godMode && !cont) putVarField(o, 2, 9);
        if (c.infSpecial && !train) { Bytes t; putVarField(t, 3, 1); putLenField(o, 55, t); }
        for (auto& kv : stat) if (!seenStat.count(kv.first)) putLenField(o, 34, encEntry(kv.first, kv.second));
        for (auto& kv : perm) if (!seenPerm.count(kv.first)) putLenField(o, 51, encEntry(kv.first, kv.second));
        return o;
    }

    Bytes patchSlot(const Bytes& raw) {
        std::vector<Field> fs; if (!parse(raw, 0, raw.size(), fs)) { ok = false; return raw; }
        Bytes o;
        for (auto& f : fs) {
            if (f.num == 1 && f.wt == 2) putLenField(o, 1, patchPlayer(slice(raw, f)));
            else if (f.num == 4 && f.wt == 2) putLenField(o, 4, patchAssist(slice(raw, f)));
            else putRaw(o, raw, f);
        }
        return o;
    }

    // Trả về false nếu save không parse được (khi đó KHÔNG ghi gì).
    bool patchSave(const Bytes& in, Bytes& out) {
        ok = true;
        std::vector<Field> fs; if (!parse(in, 0, in.size(), fs) || fs.empty()) return false;
        bool unl = false; Bytes o;
        for (auto& f : fs) {
            if (f.num == 6 && f.wt == 0 && c.unlockAll) { putVarField(o, 6, 99); unl = true; }
            else if (f.num == 17 && f.wt == 2) putLenField(o, 17, patchSlot(slice(in, f)));
            else putRaw(o, in, f);
        }
        if (c.unlockAll && !unl) putVarField(o, 6, 99);
        if (!ok) return false;
        out.swap(o);
        return true;
    }
};

} // namespace asp
