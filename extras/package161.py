#!/usr/bin/env python3
"""YouTubePro 1.6.1: fix YTLite.dylib CydiaSubstrate load command to @rpath.

1.6.0 crashed in AppNext guest: source-built YTLite.dylib referenced
/Library/Frameworks/CydiaSubstrate.framework/CydiaSubstrate (absolute).
Bundled framework is resolved via @rpath like every other tweak.
In-place load-command string rewrite (new path shorter, NUL-padded).
"""
import os, plistlib, struct, sys, zipfile, hashlib
import importlib.util
spec = importlib.util.spec_from_file_location('p156', os.path.expanduser('~/workspace/mark02-recreate/work156/package156.py'))
p156 = importlib.util.module_from_spec(spec)
os.chdir(os.path.expanduser('~/workspace/mark02-recreate/work156'))
spec.loader.exec_module(p156)

SRC = os.path.expanduser('~/workspace/mark02-recreate/yt-latest-user.ipa')
DYLIB = os.path.expanduser('~/workspace/mark02-recreate/work160/YTLite.dylib')
OUT = os.path.expanduser('~/workspace/mark02-recreate/work161/YouTubePro_21.24.3_1.6.1.ipa')
MOD = '1.6.1'
OLD = b'/Library/Frameworks/CydiaSubstrate.framework/CydiaSubstrate'
NEW = b'@rpath/CydiaSubstrate.framework/CydiaSubstrate'

def macho_slices(data):
    """Yield (offset, size) of Mach-O slices (thin or fat)."""
    if len(data) < 4: return
    magic = data[:4]
    if magic == b'\xcf\xfa\xed\xfe':
        yield 0, len(data)
    elif magic == b'\xca\xfe\xba\xbe':
        n, = struct.unpack_from('>I', data, 4)
        for i in range(n):
            off, size = struct.unpack_from('>II', data, 8 + i*20 + 8)
            yield off, size

def load_cmds(data, base=0):
    ncmds, sizeofcmds = struct.unpack_from('<II', data, base+16)
    off = base + 32
    for _ in range(ncmds):
        cmd, cmdsize = struct.unpack_from('<II', data, off)
        yield off, cmd, cmdsize
        off += cmdsize

def cmd_name(data, off, cmdsize):
    nameoff, = struct.unpack_from('<I', data, off+8)
    return bytes(data[off+nameoff:off+cmdsize]).split(b'\0')[0]

def fix_substrate(data):
    ba = bytearray(data); fixed = 0
    for base, _ in macho_slices(data):
        for off, cmd, cmdsize in load_cmds(ba, base):
            if cmd in (0xc, 0x80000018) and cmd_name(ba, off, cmdsize) == OLD:
                nameoff, = struct.unpack_from('<I', ba, off+8)
                start = off + nameoff
                ba[start:off+cmdsize] = NEW.ljust(cmdsize-nameoff, b'\0')
                fixed += 1
    return bytes(ba), fixed

def substrate_refs(data):
    refs = []
    for base, _ in macho_slices(data):
        for off, cmd, cmdsize in load_cmds(data, base):
            if cmd in (0xc, 0x80000018):
                n = cmd_name(data, off, cmdsize)
                if b'CydiaSubstrate' in n: refs.append(n.decode())
    return refs

def main():
    new_dylib, fixed = fix_substrate(open(DYLIB,'rb').read())
    print('YTLite.dylib substrate fix count', fixed, substrate_refs(new_dylib))
    assert fixed == 1 and substrate_refs(new_dylib) == [NEW.decode()]
    open(os.path.expanduser('~/workspace/mark02-recreate/work161/YTLite.dylib'),'wb').write(new_dylib)

    zin = zipfile.ZipFile(SRC)
    total = 0; bad = []; checked = 0
    with zipfile.ZipFile(OUT, 'w', zipfile.ZIP_DEFLATED) as zout:
        for item in zin.infolist():
            n = item.filename
            data = zin.read(n)
            if n == 'Payload/YouTube.app/Frameworks/YTLite.dylib':
                data = new_dylib
                print('replaced YTLite.dylib', len(data))
            elif n.endswith('YTLite.bundle/ja.lproj/Localizable.strings'):
                data = p156.patch_strings(data, True)
            elif n.endswith('YTLite.bundle/en.lproj/Localizable.strings'):
                data = p156.patch_strings(data, False)
            if n.endswith('.app/Info.plist') or n.endswith('.appex/Info.plist'):
                info = plistlib.loads(data)
                info['CFBundleShortVersionString'] = MOD
                info['CFBundleVersion'] = MOD
                if n.count('/') == 2:
                    info['YTPEBaseVersion'] = '21.24.3'
                    info['YTPEModVersion'] = MOD
                    info['NSPhotoLibraryAddUsageDescription'] = 'This lets YouTubePro save downloaded videos to your photo library.'
                    info['UIFileSharingEnabled'] = True
                    info['LSSupportsOpeningDocumentsInPlace'] = True
                data = plistlib.dumps(info, fmt=plistlib.FMT_BINARY)
            # fix any absolute substrate ref in any Mach-O, then dedupe rpaths
            data, f = fix_substrate(data)
            if f: print('fixed substrate ref in', n, f)
            data, d = p156.dedupe_rpaths(data)
            total += d
            # verify
            refs = substrate_refs(data)
            if refs:
                checked += 1
                for r in refs:
                    if r != NEW.decode(): bad.append((n, r))
            zi = zipfile.ZipInfo(n, date_time=item.date_time)
            zi.compress_type = item.compress_type
            zi.external_attr = item.external_attr
            zi.create_system = item.create_system
            zout.writestr(zi, data)
    print('substrate-ref files checked', checked, 'bad', bad)
    assert not bad
    print(OUT, os.path.getsize(OUT), 'deduped rpaths', total)
    print('sha256', hashlib.sha256(open(OUT,'rb').read()).hexdigest())

if __name__ == '__main__':
    main()
