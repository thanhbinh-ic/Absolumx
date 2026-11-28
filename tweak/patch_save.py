#!/usr/bin/env python3
"""Patch Absolum Save.bin (protobuf-net) - v1.1 save patcher.

Strategy: parse the file into protobuf fields, rebuild ONLY the fields we
change (re-encoding them with fresh length prefixes), and copy every other
field byte-for-byte from the original. Unknown fields survive untouched.

Fix values are stored as a nested message {1: raw int}; value = raw/65536.
CO_* custom-option values are Fix too: stored value 100 means x1.0.
"""
import sys
from parse_save import parse_fields, parse_fix, parse_dict_fix, signed_varint

FIX = 65536


def enc_varint(n):
    out = bytearray()
    while True:
        b = n & 0x7F
        n >>= 7
        if n:
            out.append(b | 0x80)
        else:
            out.append(b)
            return bytes(out)


def enc_tag(num, wt):
    return enc_varint((num << 3) | wt)


def enc_varint_field(num, value):
    # negative ints are written by protobuf-net as 10-byte sign-extended varints
    if value < 0:
        value += 1 << 64
    return enc_tag(num, 0) + enc_varint(value)


def enc_len_field(num, payload):
    return enc_tag(num, 2) + enc_varint(len(payload)) + payload


def enc_fix(value):
    """float value -> Fix message bytes {1: raw}."""
    raw = int(round(value * FIX))
    return enc_varint_field(1, raw)


def raw_field(buf, f):
    return bytes(buf[f["start"]:f["end"]])


def patch_fix_dict_entry(buf, f, new_values):
    """One Dictionary<string,Fix> entry. Returns new bytes (or original)."""
    raw = bytes(f["value"])
    key, _ = parse_dict_fix(raw)
    if key in new_values:
        entry = enc_len_field(1, key.encode("utf-8")) + enc_len_field(2, enc_fix(new_values[key]))
        return entry
    return raw


def patch_assist(buf, raw):
    fs = parse_fields(raw, 0, len(raw))
    out = bytearray()
    for x in fs:
        if x["num"] == 1:
            out += enc_varint_field(1, 1000)   # damageBonusMultiplier x10
        elif x["num"] == 2:
            out += enc_varint_field(2, 0)      # damageReceivedMultiplier x0
        else:
            out += raw_field(raw, x)
    return bytes(out)


def patch_training(buf, raw):
    fs = parse_fields(raw, 0, len(raw))
    out = bytearray()
    for x in fs:
        if x["num"] == 3:
            out += enc_varint_field(3, 1)      # infiniteSpecial = true
        else:
            out += raw_field(raw, x)
    return bytes(out)


# ---- what we change in the active slot's PlayerState ----
CO_PATCH = {
    "Perma.CO_DamageTaken": 0,        # damage taken x0 -> clamped to x0.1 in code
    "Perma.CO_ManaGain": 10000,       # mana gain x100 (per-gain cap 1000)
    "Perma.CO_Heal": 10000,           # healing x100
    "Perma.CO_CrystalDropped": 10000,  # crystal (meta currency) drops x100
    "Perma.CO_Shop_Prices": 1,        # shop prices x0.01
    "Perma.CO_NonRitualDamage": 1000,  # player damage x10 (non-ritual)
    "Perma.CO_RitualDamage": 1000,    # player damage x10 (ritual)
}
STAT_PATCH = {
    "Life": 9999.0,
    "Revive": 99.0,
    "Ulti": 99.0,
    "Gold": 99999.0,
}


def patch_player(buf, raw):
    fs = parse_fields(raw, 0, len(raw))
    out = bytearray()
    for x in fs:
        if x["num"] == 40:            # hubGold
            out += enc_varint_field(40, 999999)
        elif x["num"] == 11:          # starCount
            out += enc_varint_field(11, 999)
        elif x["num"] == 2:           # continues
            out += enc_varint_field(2, 9)
        elif x["num"] == 34:          # baseStatOverride dict entry
            out += enc_len_field(34, patch_fix_dict_entry(buf, x, STAT_PATCH))
        elif x["num"] == 51:          # permanentKeysByName dict entry
            out += enc_len_field(51, patch_fix_dict_entry(buf, x, CO_PATCH))
        elif x["num"] == 55:          # trainingConfig
            out += enc_len_field(55, patch_training(buf, bytes(x["value"])))
        else:
            out += raw_field(raw, x)
    return bytes(out)


def patch_slot(buf, raw):
    fs = parse_fields(raw, 0, len(raw))
    out = bytearray()
    for x in fs:
        if x["num"] == 1:             # playerArray
            out += enc_len_field(1, patch_player(buf, bytes(x["value"])))
        elif x["num"] == 4:           # assistModeModifier
            out += enc_len_field(4, patch_assist(buf, bytes(x["value"])))
        else:
            out += raw_field(raw, x)
    return bytes(out)


def patch_save(data):
    fields = parse_fields(data, 0, len(data))
    slot_id = None
    for f in fields:
        if f["num"] == 18 and f["wt"] == 0:
            slot_id = signed_varint(f["value"])
    out = bytearray()
    slot_index = -1
    for f in fields:
        if f["num"] == 6 and f["wt"] == 0:
            out += enc_varint_field(6, 99)   # nextUnlockablePackId: unlock all
        elif f["num"] == 17 and f["wt"] == 2:
            slot_index += 1
            raw = bytes(f["value"])
            if slot_id is not None and slot_index == slot_id:
                out += enc_len_field(17, patch_slot(data, raw))
            else:
                # inactive slot: only patch assist modifiers (harmless, future runs)
                out += enc_len_field(17, patch_slot(data, raw))
        else:
            out += raw_field(data, f)
    return bytes(out)


if __name__ == "__main__":
    src, dst = sys.argv[1], sys.argv[2]
    data = open(src, "rb").read()
    patched = patch_save(data)
    open(dst, "wb").write(patched)
    print("in:  %s (%d bytes)" % (src, len(data)))
    print("out: %s (%d bytes)" % (dst, len(patched)))
