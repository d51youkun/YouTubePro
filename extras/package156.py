#!/usr/bin/env python3
"""Package YouTubePro IPA from the 21.24.3 base + own extras dylib.

Fixes the 1.2.0 launch crash: neutralizing the YTLite load command into
LC_RPATH '@executable_path/Frameworks' duplicated an existing rpath and
dyld refused to dlopen the main executable. This packager removes load
commands cleanly (shifting the rest up) and dedupes LC_RPATH entries in
every Mach-O in the bundle.
"""
import os, plistlib, re, struct, sys, zipfile

SRC = os.path.expanduser('~/workspace/mark02-recreate/yt-latest-user.ipa')
DYLIB = 'YouTubeProExtras.dylib'
OUT = 'YouTubePro_21.24.3_5.2.2.ipa'
MOD = sys.argv[1] if len(sys.argv) > 1 else '1.3.0'
EXE = 'Payload/YouTube.app/YouTube'
ENTRY = 'Payload/YouTube.app/Frameworks/YouTubeProExtras.dylib'
LOAD = b'@rpath/YouTubeProExtras.dylib'
LC_RPATH = 0x8000001c


def cmds(ba):
    ncmds, sizeofcmds = struct.unpack_from('<II', ba, 16)
    out, off = [], 32
    for _ in range(ncmds):
        cmd, cmdsize = struct.unpack_from('<II', ba, off)
        out.append((off, cmd, cmdsize))
        off += cmdsize
    return ncmds, sizeofcmds, out


def cmd_name(ba, off, cmdsize):
    nameoff, = struct.unpack_from('<I', ba, off + 8)
    return bytes(ba[off + nameoff:off + cmdsize]).split(b'\0')[0]


def remove_cmds(ba, drop_offsets):
    """Remove load commands at given offsets, shifting the rest up."""
    if not drop_offsets:
        return ba
    ncmds, sizeofcmds, lst = cmds(ba)
    end = 32 + sizeofcmds
    keep = b''.join(bytes(ba[o:o + s]) for o, c, s in lst if o not in drop_offsets)
    removed = sum(s for o, c, s in lst if o in drop_offsets)
    ba[32:end] = keep + b'\0' * removed
    struct.pack_into('<II', ba, 16, ncmds - len(drop_offsets), sizeofcmds - removed)
    return ba


def dedupe_rpaths(data):
    if len(data) < 32 or data[:4] != b'\xcf\xfa\xed\xfe':
        return data, 0
    ba = bytearray(data)
    seen, drop = set(), set()
    for off, cmd, cmdsize in cmds(ba)[2]:
        if cmd == LC_RPATH:
            p = cmd_name(ba, off, cmdsize)
            if p in seen:
                drop.add(off)
            seen.add(p)
    if drop:
        ba = remove_cmds(ba, drop)
    return bytes(ba), len(drop)


def patch_exe(data):
    ba = bytearray(data)
    for off, cmd, cmdsize in cmds(ba)[2]:
        if cmd in (0x0c, 0x80000018) and cmd_name(ba, off, cmdsize) == LOAD:
            print('extras load cmd already present')
            return bytes(ba)
    # add extras load cmd in header space
    ncmds, sizeofcmds, lst = cmds(ba)
    min_fileoff = None
    for off, cmd, cmdsize in lst:
        if cmd == 0x19:
            fileoff, filesize = struct.unpack_from('<QQ', ba, off + 40)
            if filesize > 0 and fileoff > 0:
                min_fileoff = fileoff if min_fileoff is None else min(min_fileoff, fileoff)
    off = 32 + sizeofcmds
    path = LOAD + b'\0'
    cmdsize = 24 + ((len(path) + 7) // 8) * 8
    assert off + cmdsize <= min_fileoff
    ba[off:off + cmdsize] = struct.pack('<IIIIII', 0x80000018, cmdsize, 24, 2, 0, 0) + path.ljust(cmdsize - 24, b'\0')
    struct.pack_into('<II', ba, 16, ncmds + 1, sizeofcmds + cmdsize)
    return bytes(ba)



def _translations():
    src = open('Translations.m').read()
    pairs = re.findall(r'@"((?:[^"\\]|\\.)*)"\s*:\s*@"((?:[^"\\]|\\.)*)"', src)
    def unesc(x):
        return x.encode().decode('unicode_escape').encode('latin1').decode('utf-8', 'replace')
    return {unesc(k): unesc(v) for k, v in pairs}

TRANS = _translations()

def rebrand(text):
    if not isinstance(text, str):
        return text
    for a, b in [('YouTube Plus', 'YouTubePro'), ('YouTubePlus', 'YouTubePro'),
                 ('YTPlus', 'YouTubePro'), ('Dayanch96', '夏村洋平'),
                 ('dayanch96', '夏村洋平'), ('dvntm0', '夏村洋平'), ('dvntm', '夏村洋平')]:
        text = text.replace(a, b)
    return text

def patch_strings(data, japanese):
    try:
        d = plistlib.loads(data)
    except Exception:
        return data
    if not isinstance(d, dict):
        return data
    out = {}
    for k, v in d.items():
        if japanese and k in TRANS:
            v = TRANS[k]
        out[k] = rebrand(v)
    return plistlib.dumps(out, fmt=plistlib.FMT_BINARY)

def main():
    zin = zipfile.ZipFile(SRC)
    dylib = open(DYLIB, 'rb').read()
    total_dedup = 0
    with zipfile.ZipFile(OUT, 'w', zipfile.ZIP_DEFLATED) as zout:
        for item in zin.infolist():
            n = item.filename
            data = zin.read(n)
            if n.endswith('YTLite.bundle/ja.lproj/Localizable.strings'):
                data = patch_strings(data, True)
            elif n.endswith('YTLite.bundle/en.lproj/Localizable.strings'):
                data = patch_strings(data, False)
            if n == EXE:
                data = patch_exe(data)
            elif n.endswith('.app/Info.plist') or n.endswith('.appex/Info.plist'):
                info = plistlib.loads(data)
                info['CFBundleShortVersionString'] = MOD
                info['CFBundleVersion'] = MOD
                if n.count('/') == 2:
                    info['YTPEBaseVersion'] = '21.24.3'
                    info['YTPEYTPlusVersion'] = '5.2.2'
                    info['YTPEModVersion'] = MOD
                    info['NSPhotoLibraryAddUsageDescription'] = 'This lets YouTubePro save downloaded videos to your photo library.'
                    info['NSSupportsLiveActivities'] = False
                data = plistlib.dumps(info, fmt=plistlib.FMT_BINARY)
            data, d = dedupe_rpaths(data)
            if d:
                print('deduped', d, 'rpath(s) in', n)
                total_dedup += d
            zi = zipfile.ZipInfo(n, date_time=item.date_time)
            zi.compress_type = item.compress_type
            zi.external_attr = item.external_attr
            zi.create_system = item.create_system
            zout.writestr(zi, data)
        dylib, d = dedupe_rpaths(dylib)
        total_dedup += d
        zi = zipfile.ZipInfo(ENTRY)
        zi.compress_type = zipfile.ZIP_DEFLATED
        zi.external_attr = 0o755 << 16
        zi.create_system = 3
        zout.writestr(zi, dylib)
    print(OUT, os.path.getsize(OUT), 'mod', MOD, 'deduped total', total_dedup)


if __name__ == '__main__':
    main()
