#!/usr/bin/env python3
"""Generic protobuf-wire parser for Absolum Save.bin (protobuf-net).

Reads the save into a tree of fields with byte offsets, decodes known
message types using the field map from the decompiled IL, and prints a
readable dump. Unknown nested messages are kept as raw bytes.

Fix = struct with a single int `raw`; value = raw / 65536.
protobuf-net: negative int32/int64 -> 10-byte varint (sign-extended).
Dictionary<string, Fix> -> repeated entries {1: key, 2: Fix message}.
"""
import sys

FIX_SCALE = 65536

# ---- schema: message name -> {tag: (name, kind)} ----
# kind: 'varint' (int/long/bool), 'string', 'fix' (Fix message),
#       'msg:<Type>', 'rep_msg:<Type>', 'dict_fix' (Dictionary<string,Fix>),
#       'bytes' (unknown length-delimited, keep raw)
SCHEMA = {
    "SaveGame": {
        6: ("nextUnlockablePackId", "varint"),
        7: ("accumulatedXp", "varint"),
        8: ("stageResultList", "rep_msg:StageBestResults"),
        9: ("storySaveSlotArray", "rep_msg:StorySaveSlot"),
        11: ("trainingLessonCompletedArray", "rep_bool_array"),
        13: ("survivalResultArray", "rep_msg:SurvivalResult"),
        16: ("playableInfoByPlayableId", "rep_msg:PlayableCharacterInfo"),
        17: ("adventureSaveSlotArray", "rep_msg:AdventureSaveSlot"),
        18: ("adventureSaveSlotId", "varint"),
        19: ("lastUserFacingPatchVersion", "string"),
        20: ("earnedAchievementList", "rep_string"),
    },
    "StorySaveSlot": {
        1: ("difficultyId", "varint"),
        2: ("stageId", "varint"),
    },
    "AdventureSaveSlot": {
        1: ("playerArray", "rep_msg:PlayerState"),
        2: ("pastRunInfoList", "rep_msg:PastRunInformation"),
        3: ("lastModificationDateTime", "varint"),
        4: ("assistModeModifier", "rep_msg:AssistModeModifier"),
        5: ("uniqueGlobalIdentifier", "string"),
    },
    "AssistModeModifier": {
        1: ("damageBonusMultiplier", "varint"),
        2: ("damageReceivedMultiplier", "varint"),
    },
    "PlayerState": {
        2: ("continues", "varint"),
        4: ("bankedLife", "fix"),
        6: ("score", "varint"),
        11: ("starCount", "varint"),
        12: ("weaponInHandRef", "msg:AssetRef"),
        13: ("weaponInHandLife", "fix"),
        14: ("didTakeDamage", "varint"),
        20: ("comboDamages", "fix"),
        21: ("isFromRunOver", "varint"),
        22: ("isFromRunOverByWinning", "varint"),
        23: ("innerPlayableIndex", "varint"),
        24: ("playablePalette", "varint"),
        26: ("isFromRunOverBySurrender", "varint"),
        31: ("allyId", "varint"),
        32: ("allyWeaponInHandRef", "msg:AssetRef"),
        33: ("allyWeaponInHandLife", "fix"),
        34: ("baseStatOverride", "dict_fix"),
        40: ("hubGold", "varint"),
        43: ("playerInventory", "rep_msg:InventoryItem"),
        44: ("goldRushMaxReward", "varint"),
        45: ("goldRushMaxTimerForZeroReward", "varint"),
        46: ("companionList", "rep_msg:Companion"),
        48: ("startingSceneId", "varint"),
        49: ("currentLevel", "msg:AssetRef"),
        50: ("runKeysByName", "dict_fix"),
        51: ("permanentKeysByName", "dict_fix"),
        52: ("permanentKeysByPlayableIndex", "rep_msg:DictIntDictFix"),
        53: ("friendlyFireEnabled", "varint"),
        54: ("comboHitCount", "varint"),
        55: ("trainingConfig", "msg:TrainingConfig"),
        56: ("promisedPickupList", "rep_msg:InventoryItem"),
        57: ("goldRushStartingTimerForMaxReward", "varint"),
        58: ("telekinesisProjectileList", "rep_msg:Projectile"),
        61: ("combatStyle", "varint"),
        62: ("nonInventoryBuffList", "rep_msg:Buff"),
        63: ("runGenerated", "msg:GeneratedRun"),
        64: ("randomSeed", "varint"),
        65: ("playableCharacterOverride", "msg:PlayableCharacter"),
        66: ("newPickupUnlocked", "rep_msg:AssetRef"),
        68: ("landmarkCooldown", "varint"),
        69: ("comboTimer", "varint"),
        70: ("killCount", "varint"),
        71: ("lastComboHitCount", "varint"),
        72: ("lastComboDamages", "varint"),
        73: ("lastComboLabel", "string"),
        74: ("goldComboReward", "varint"),
        75: ("barkCooldownByEvent", "rep_msg:DicoEntry"),
        76: ("barkPlayedByEvent", "dict_string"),
        77: ("shopItemListByCharacterDataPath", "rep_msg:DictEntry"),
        78: ("forbiddenLandmarkList", "rep_msg:Landmark"),
        79: ("respawnAtHubCenter", "varint"),
        80: ("toggleLexiconShowDetail", "varint"),
        81: ("lastCharacterThatHitMeRef", "msg:AssetRef"),
        82: ("onlineMachineId", "msg:MachineId"),
        83: ("onlineName", "string"),
        84: ("totalEllapsedFrames", "varint"),
        85: ("lastHitWasFromEnvironment", "varint"),
        86: ("ritualFamilyDropWeightsList", "rep_msg:NameProb"),
        87: ("pickupRefPathsDropWeightsList", "rep_msg:NameProb"),
        88: ("playableEmote", "varint"),
        89: ("customModeKeysSlotArray", "rep_msg:KeyDictWrapped"),
        90: ("saveGameGuid", "string"),
        91: ("codeBuffList", "rep_msg:Buff"),
    },
    "TrainingConfig": {
        1: ("aiDifficulty", "varint"),
        2: ("infiniteStars", "varint"),
        3: ("infiniteSpecial", "varint"),
        4: ("spawnableIndexA", "varint"),
        5: ("spawnableIndexB", "varint"),
        6: ("spawnableIndexC", "varint"),
        7: ("spawnableIndexD", "varint"),
        8: ("spawnableIndexE", "varint"),
    },
    "AssetRef": {
        1: ("Path", "string"),
    },
    "StageBestResults": {
        1: ("leaderboardId", "string"),
        2: ("results", "rep_msg:BestResults"),
    },
    "BestResults": {
        1: ("id", "string"),
        2: ("score", "varint"),
        3: ("time", "varint"),
    },
    "PlayableCharacterInfo": {
        1: ("alternativeMovesProgression", "varint"),
        2: ("secondsPlayed", "varint"),
        3: ("altMoveConfigByController", "rep_msg:AltMoveConfig"),
    },
    "KeyDictWrapped": {
        1: ("keyDico", "dict_fix"),
    },
    "DictIntDictFix": {
        1: ("key", "varint"),
        2: ("value", "dict_fix"),
    },
}


def read_varint(buf, pos):
    result = 0
    shift = 0
    start = pos
    while True:
        b = buf[pos]
        pos += 1
        result |= (b & 0x7F) << shift
        if not (b & 0x80):
            break
        shift += 7
        if shift >= 70:
            raise ValueError("varint too long at %d" % start)
    return result, pos


def signed_varint(u, bits=64):
    # protobuf-net writes negative int32 as 10-byte sign-extended varint
    if u >= (1 << (bits - 1)):
        return u - (1 << bits)
    return u


def parse_fields(buf, start, end):
    """Parse one protobuf message body. Returns list of Field dicts."""
    fields = []
    pos = start
    while pos < end:
        fstart = pos
        tag, pos = read_varint(buf, pos)
        num, wt = tag >> 3, tag & 7
        if num == 0:
            raise ValueError("field number 0 at offset %d" % fstart)
        if wt == 0:
            v, pos = read_varint(buf, pos)
            fields.append({"num": num, "wt": 0, "value": v, "start": fstart, "end": pos})
        elif wt == 2:
            ln, pos = read_varint(buf, pos)
            vstart = pos
            pos += ln
            if pos > end:
                raise ValueError("length-delimited overruns message at %d" % fstart)
            fields.append({"num": num, "wt": 2, "value": buf[vstart:pos],
                           "start": fstart, "end": pos, "vstart": vstart})
        elif wt == 5:
            fields.append({"num": num, "wt": 5, "value": buf[pos:pos + 4],
                           "start": fstart, "end": pos + 4})
            pos += 4
        elif wt == 1:
            fields.append({"num": num, "wt": 1, "value": buf[pos:pos + 8],
                           "start": fstart, "end": pos + 8})
            pos += 8
        else:
            raise ValueError("unsupported wire type %d at offset %d" % (wt, fstart))
    if pos != end:
        raise ValueError("message parse ended at %d, expected %d" % (pos, end))
    return fields


def parse_fix(raw):
    """Fix message bytes -> float value (and raw int)."""
    fs = parse_fields(raw, 0, len(raw))
    for f in fs:
        if f["num"] == 1 and f["wt"] == 0:
            rawv = signed_varint(f["value"])
            return rawv, rawv / FIX_SCALE
    return None, None


def parse_dict_fix(raw):
    """One Dictionary<string,Fix> entry -> (key, fix_raw, fix_value)."""
    fs = parse_fields(raw, 0, len(raw))
    key, fixraw = None, None
    for f in fs:
        if f["num"] == 1 and f["wt"] == 2:
            key = bytes(f["value"]).decode("utf-8", "replace")
        elif f["num"] == 2 and f["wt"] == 2:
            fixraw, _ = parse_fix(bytes(f["value"]))
    return key, fixraw


def decode_field(type_name, f):
    """Decode one field using schema. Returns (label, python value, raw_bytes)."""
    schema = SCHEMA.get(type_name, {})
    name, kind = schema.get(f["num"], ("field_%d" % f["num"], "unknown"))
    if f["wt"] == 0:
        v = signed_varint(f["value"])
        return name, v, None
    if f["wt"] == 2:
        raw = bytes(f["value"])
        if kind == "string":
            return name, raw.decode("utf-8", "replace"), None
        if kind == "fix":
            r, val = parse_fix(raw)
            return name, val, r
        if kind == "dict_fix":
            k, r = parse_dict_fix(raw)
            return name, (k, r / FIX_SCALE if r is not None else None), r
        if kind == "dict_string":
            fs = parse_fields(raw, 0, len(raw))
            kv = {}
            for x in fs:
                if x["wt"] == 2:
                    kv.setdefault(x["num"], []).append(bytes(x["value"]).decode("utf-8", "replace"))
            return name, kv, None
        if kind.startswith("msg:"):
            return name, ("<msg %s>" % kind[4:], raw), raw
        if kind.startswith("rep_msg:"):
            return name, ("<msg %s>" % kind[8:], raw), raw
        if kind in ("rep_string", "rep_bool_array"):
            # packed or single: try utf-8
            try:
                return name, raw.decode("utf-8", "replace"), None
            except Exception:
                return name, raw.hex(), None
        # unknown length-delimited: printable string?
        try:
            s = raw.decode("utf-8")
            if all(32 <= ord(c) < 127 or c in "\n\r\t" for c in s) and len(s) >= 1:
                return name, s, None
        except Exception:
            pass
        return name, "<%d bytes: %s>" % (len(raw), raw[:32].hex()), raw
    return name, "<wt%d %s>" % (f["wt"], bytes(f["value"]).hex() if isinstance(f["value"], (bytes, bytearray)) else f["value"]), None


def dump(buf, type_name="SaveGame", indent=0, max_depth=6, out=None):
    fields = parse_fields(buf, 0, len(buf))
    schema = SCHEMA.get(type_name, {})
    lines = []
    for f in fields:
        name, kind = schema.get(f["num"], ("field_%d" % f["num"], "unknown"))
        pad = "  " * indent
        if f["wt"] == 0:
            v = signed_varint(f["value"])
            lines.append("%s%s = %d  (tag %d, @%d)" % (pad, name, v, f["num"], f["start"]))
        elif f["wt"] == 2:
            raw = bytes(f["value"])
            if kind == "string":
                lines.append("%s%s = %r (tag %d, @%d)" % (pad, name, raw.decode("utf-8", "replace"), f["num"], f["start"]))
            elif kind == "fix":
                r, val = parse_fix(raw)
                lines.append("%s%s = %s (raw %d, tag %d, @%d)" % (pad, name, val, r, f["num"], f["start"]))
            elif kind == "dict_fix":
                k, r = parse_dict_fix(raw)
                lines.append("%s%s[%r] = %s (raw %s, tag %d, @%d)" % (pad, name, k, (r / FIX_SCALE if r is not None else None), r, f["num"], f["start"]))
            elif kind == "dict_string":
                fs = parse_fields(raw, 0, len(raw))
                kv = {}
                for x in fs:
                    if x["wt"] == 2:
                        kv.setdefault(x["num"], []).append(bytes(x["value"]).decode("utf-8", "replace"))
                lines.append("%s%s = %r (tag %d, @%d)" % (pad, name, kv, f["num"], f["start"]))
            elif kind.startswith("msg:") and indent < max_depth:
                sub = kind[4:]
                lines.append("%s%s: (tag %d, @%d)" % (pad, name, f["num"], f["start"]))
                lines.extend(dump(raw, sub, indent + 1, max_depth))
            elif kind.startswith("rep_msg:") and indent < max_depth:
                sub = kind[8:]
                lines.append("%s%s[]: (tag %d, @%d)" % (pad, name, f["num"], f["start"]))
                lines.extend(dump(raw, sub, indent + 1, max_depth))
            elif kind == "rep_string":
                try:
                    lines.append("%s%s = %r (tag %d, @%d)" % (pad, name, raw.decode("utf-8", "replace"), f["num"], f["start"]))
                except Exception:
                    lines.append("%s%s = <%d bytes> (tag %d, @%d)" % (pad, name, len(raw), f["num"], f["start"]))
            elif kind == "rep_bool_array":
                # packed bools
                vals = list(raw)
                lines.append("%s%s = %r (tag %d, @%d)" % (pad, name, vals, f["num"], f["start"]))
            else:
                try:
                    s = raw.decode("utf-8")
                    if s and all(32 <= ord(c) < 127 or c in "\n\r\t" for c in s):
                        lines.append("%s%s = %r (tag %d, @%d, %d bytes)" % (pad, name, s, f["num"], f["start"], len(raw)))
                    else:
                        raise ValueError
                except Exception:
                    lines.append("%s%s = <%d bytes @%d: %s%s> (tag %d)" % (pad, name, len(raw), f["start"], raw[:24].hex(), "..." if len(raw) > 24 else "", f["num"]))
        else:
            lines.append("%s%s = <wt%d> (tag %d, @%d)" % (pad, name, f["wt"], f["num"], f["start"]))
    return lines


if __name__ == "__main__":
    path = sys.argv[1]
    data = open(path, "rb").read()
    print("file: %s (%d bytes)" % (path, len(data)))
    for line in dump(data):
        print(line)
