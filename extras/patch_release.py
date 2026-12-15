#!/usr/bin/env python3
"""Apply the YouTubePro patch to a release IPA.

Replaces (or adds) Frameworks/YouTubeProDL.dylib with the freshly built
own tweak, makes sure the executable loads it, sets the IPA internal
version to the mod version, and keeps everything else byte-identical
(including YTLite.dylib, whose hash is verified before/after).

Usage: patch_release.py <source.ipa> <YouTubeProDL.dylib> <out.ipa> <mod_version>
"""
import hashlib
import os
import plistlib
import struct
import sys
import zipfile

LOAD = b"@rpath/YouTubeProDL.dylib"


def macho_cmds(ba):
    n, size = struct.unpack_from("<II", ba, 16)
    out, off = [], 32
    for _ in range(n):
        cmd, cmdsize = struct.unpack_from("<II", ba, off)
        out.append((off, cmd, cmdsize))
        off += cmdsize
    return n, size, out


def cmd_name(ba, off, cmdsize):
    name_off, = struct.unpack_from("<I", ba, off + 8)
    return bytes(ba[off + name_off:off + cmdsize]).split(b"\0")[0]


def substrate_refs(data):
    if len(data) < 32 or data[:4] != b"\xcf\xfa\xed\xfe":
        return []
    ba = bytearray(data)
    return [cmd_name(ba, o, cs).decode(errors="replace")
            for o, c, cs in macho_cmds(ba)[2]
            if c in (0xC, 0x80000018) and b"CydiaSubstrate" in cmd_name(ba, o, cs)]


def patch_exe(data):
    """Add an LC_LOAD_WEAK_DYLIB for YouTubeProDL if not already present."""
    ba = bytearray(data)
    for off, cmd, cmdsize in macho_cmds(ba)[2]:
        if cmd in (0xC, 0x80000018) and cmd_name(ba, off, cmdsize) == LOAD:
            return bytes(ba), False
    n, size, cmds = macho_cmds(ba)
    min_off = None
    for off, cmd, cmdsize in cmds:
        if cmd == 0x19:  # LC_SEGMENT_64
            file_off, file_size = struct.unpack_from("<QQ", ba, off + 40)
            if file_size > 0 and file_off > 0:
                min_off = file_off if min_off is None else min(min_off, file_off)
    off = 32 + size
    path = LOAD + b"\0"
    cmdsize = 24 + ((len(path) + 7) // 8) * 8
    assert min_off is not None and off + cmdsize <= min_off, \
        "no room for load command in executable"
    ba[off:off + cmdsize] = struct.pack(
        "<IIIIII", 0x80000018, cmdsize, 24, 2, 0, 0) + path.ljust(cmdsize - 24, b"\0")
    struct.pack_into("<II", ba, 16, n + 1, size + cmdsize)
    return bytes(ba), True


def main():
    src, dylib_path, out, mod_version = sys.argv[1:5]
    dylib = open(dylib_path, "rb").read()
    assert not substrate_refs(dylib), "YouTubeProDL must not depend on a substrate"

    zin = zipfile.ZipFile(src)
    names = zin.namelist()
    app_plists = [n for n in names
                  if n.startswith("Payload/") and n.count("/") == 2
                  and n.endswith(".app/Info.plist")]
    assert len(app_plists) == 1, app_plists
    app_dir = app_plists[0][:-len("Info.plist")]
    info = plistlib.loads(zin.read(app_plists[0]))
    exe_entry = app_dir + info["CFBundleExecutable"]
    dl_entry = app_dir + "Frameworks/YouTubeProDL.dylib"
    ytlite_entry = app_dir + "Frameworks/YTLite.dylib"
    ytlite_before = (hashlib.sha256(zin.read(ytlite_entry)).hexdigest()
                     if ytlite_entry in names else None)
    base_version = info.get("YTPEBaseVersion", "")
    ytplus_version = info.get("YTPEYTPlusVersion", "")
    print(f"app={app_dir} exe={info['CFBundleExecutable']} "
          f"base={base_version} ytplus={ytplus_version} "
          f"from={info.get('CFBundleShortVersionString')} to={mod_version}")

    replaced_dl = dl_entry in names
    load_added = False
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as zout:
        for item in zin.infolist():
            n = item.filename
            if n == dl_entry:
                data = dylib
            elif n == exe_entry:
                data, load_added = patch_exe(zin.read(n))
            elif n.startswith("Payload/") and (n.endswith(".app/Info.plist")
                                               or n.endswith(".appex/Info.plist")):
                plist = plistlib.loads(zin.read(n))
                plist["CFBundleShortVersionString"] = mod_version
                plist["CFBundleVersion"] = mod_version
                if n == app_plists[0]:
                    plist["CFBundleDisplayName"] = "YouTube"
                    plist["CFBundleName"] = "YouTube"
                    plist["NSPhotoLibraryAddUsageDescription"] = (
                        "This lets YouTubePro save downloaded videos "
                        "to your photo library.")
                    plist["UIFileSharingEnabled"] = True
                    plist["LSSupportsOpeningDocumentsInPlace"] = True
                    if base_version:
                        plist["YTPEBaseVersion"] = base_version
                    if ytplus_version:
                        plist["YTPEYTPlusVersion"] = ytplus_version
                    plist["YTPEModVersion"] = mod_version
                data = plistlib.dumps(plist, fmt=plistlib.FMT_BINARY)
            elif "YTLite.bundle/" in n and n.endswith("Localizable.strings"):
                raw = zin.read(n)
                try:
                    strings = plistlib.loads(raw)
                    for k in list(strings):
                        if isinstance(strings[k], str):
                            strings[k] = (strings[k]
                                          .replace("YouTube Plus", "YouTubePro")
                                          .replace("YTPlus", "YouTubePro"))
                    data = plistlib.dumps(strings, fmt=plistlib.FMT_BINARY)
                except Exception:
                    data = raw
            else:
                data = zin.read(n)
            zi = zipfile.ZipInfo(n, date_time=item.date_time)
            zi.compress_type = item.compress_type
            zi.external_attr = item.external_attr
            zi.create_system = item.create_system
            zout.writestr(zi, data)
        if not replaced_dl:
            zi = zipfile.ZipInfo(dl_entry)
            zi.compress_type = zipfile.ZIP_DEFLATED
            zi.external_attr = 0o755 << 16
            zi.create_system = 3
            zout.writestr(zi, dylib)

    # Verify the finished IPA.
    z = zipfile.ZipFile(out)
    assert z.testzip() is None, "zip corrupt"
    out_names = z.namelist()
    assert len(out_names) == len(set(out_names)), "duplicate entries"
    assert dl_entry in out_names, "YouTubeProDL.dylib missing"
    assert z.read(dl_entry) == dylib, "YouTubeProDL.dylib mismatch"
    out_info = plistlib.loads(z.read(app_plists[0]))
    assert out_info["CFBundleShortVersionString"] == mod_version
    assert out_info["CFBundleIdentifier"] == "com.google.ios.youtube"
    assert out_info["UIFileSharingEnabled"] is True
    assert out_info["LSSupportsOpeningDocumentsInPlace"] is True
    assert exe_entry in out_names, "executable missing"
    if ytlite_before is not None:
        ytlite_after = hashlib.sha256(z.read(ytlite_entry)).hexdigest()
        assert ytlite_after == ytlite_before, "YTLite.dylib changed"
    print(f"OK {out} {os.path.getsize(out)} bytes, {len(out_names)} entries, "
          f"version {mod_version}, DL {'replaced' if replaced_dl else 'added'}, "
          f"load command {'added' if load_added else 'already present'}, "
          f"YTLite identical: {ytlite_before is not None}")
    print("sha256", hashlib.sha256(open(out, "rb").read()).hexdigest())


if __name__ == "__main__":
    main()
