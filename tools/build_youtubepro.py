#!/usr/bin/env python3
"""Build YouTubePro IPA from a base YouTube IPA + upstream tweak deb + add-on dylib.

Works for the initial build (clean base IPA) and for auto-update rebuilds
(base = previous YouTubePro release IPA; old tweak files are stripped and
replaced). License authentication in the upstream tweak is left untouched.
"""
import argparse, hashlib, io, json, os, plistlib, re, struct, sys, tarfile, zipfile

APP = 'Payload/YouTube.app/'
KEEP_FRAMEWORK_DYLIBS = {'libswiftCompatibilitySpan.dylib'}
STRIP_APP_BUNDLES = {
    'DontEatMyContent.bundle', 'RYD.bundle', 'YTABC.bundle', 'YTLite.bundle',
    'YTVideoOverlay.bundle', 'YouGroupSettings.bundle', 'YouPiP.bundle',
    'YouQuality.bundle', 'YTKPlus.bundle',
}
STRIP_PLUGINS = {'OpenYoutubeSafariExtension.appex'}
ADDON_NAME = 'YouTubeProAddOn.dylib'
LEGACY_ADDON_NAME = 'YouTubeProPersonal.dylib'

# In-place binary string patches (replacement must fit in the original slot).
# License endpoints, defaults keys, class names and the bundle path are
# intentionally NOT patched: they are internal and patching them breaks
# authentication/settings. They are reported as internal residuals.
BINARY_PATCHES = [
    (b'YTKillerPlus', b'YouTubePro'),
    (b'YTKPlus_Backup_%@.zip', b'YouTubePro_%@.zip'),
    (b'YTKPlus_Backup.zip', b'YouTubePro.zip'),
    (b'YTKPlus_Backup_', b'YouTubePro_'),
    (b'YTKPlus Backup', b'YouTubePro'),
    (b'Please select a valid YTKPlus backup file.', b'Please select a valid YouTubePro backup.'),
    (b'This file is not a valid YTKPlus backup.', b'Not a valid YouTubePro backup file.'),
    (b'Advanced YTKPlus cleaner', b'Advanced cleaner'),
    (b'===== YTKPlus Ad Log =====', b'===== YouTubePro Log ====='),
    (b'YTKPlus_AdLog_Report.txt', b'YouTubePro_Log.txt'),
    (b'YTKPlus_AdLog.txt', b'YouTubePro.txt'),
    (b'YTKPlus Ad Log Report', b'YouTubePro Log'),
    (b'This version has been disabled. Please reinstall from repo.ikghd.me',
     b'This version has been disabled. Please update YouTubePro.'),
    (b'YTKPlus/Video', b'YTPro/Video'),
    (b'YTKPlus/Audio', b'YTPro/Audio'),
    (b'YTKPlus/Shorts', b'YTPro/Shorts'),
    (b'YTKPlus v1.0 (https://github.com/ytkplus)', b'YouTubePro'),
]


def patch_binary(data):
    counts = {}
    out = bytearray(data)
    for old, new in BINARY_PATCHES:
        assert len(new) <= len(old), (old, new)
        n = 0
        start = 0
        while True:
            i = bytes(out).find(old, start)
            if i < 0:
                break
            # Only patch whole C strings / format strings: next byte must be
            # NUL or part of the matched literal itself (already included).
            out[i:i + len(old)] = new + b'\0' * (len(old) - len(new))
            n += 1
            start = i + len(old)
        if n:
            counts[old.decode()] = n
    return bytes(out), counts


def patch_localizable(data, lang):
    d = plistlib.loads(data)
    changed = 0
    for k, v in list(d.items()):
        if not isinstance(v, str):
            continue
        nv = v
        nv = nv.replace('YTKPlus_Backup.zip', 'YouTubePro.zip')
        nv = nv.replace('YTKillerPlus', 'YouTubePro')
        nv = nv.replace('YTKPlus', 'YouTubePro')
        nv = nv.replace('repo.ikghd.me', 'YouTubePro')
        if lang == 'ja':
            nv = nv.replace('App StoreまたはTelegramからYouTubeを更新してください。',
                            'App StoreからYouTubeを更新してください。')
            nv = nv.replace('YouTubeProで互換性のあるアップデートをお待ちください。',
                            '互換性のあるアップデートをお待ちください。')
            nv = nv.replace('YouTubeProで更新してください。', '更新してください。')
        elif lang == 'en':
            nv = nv.replace('Please wait for a compatible update at YouTubePro.',
                            'Please wait for a compatible update.')
            nv = nv.replace('Please update YouTube from the App Store or Telegram.',
                            'Please update YouTube from the App Store.')
            nv = nv.replace('Renew it at YouTubePro to avoid losing access.',
                            'Renew it to avoid losing access.')
        else:
            nv = nv.replace('Telegram', 'YouTubePro')
        if nv != v:
            d[k] = nv
            changed += 1
    return plistlib.dumps(d, fmt=plistlib.FMT_BINARY), changed


def parse_deb(path):
    """Return {arcname: bytes} for files in a .deb (ar + tar)."""
    raw = open(path, 'rb').read()
    assert raw[:8] == b'!<arch>\n', 'not a deb'
    off = 8
    data_tar = None
    while off + 60 <= len(raw):
        header = raw[off:off + 60]
        name = header[0:16].decode().strip()
        size = int(header[48:58].decode().strip())
        body = raw[off + 60:off + 60 + size]
        if name.startswith('data.tar'):
            data_tar = body
            break
        off += 60 + size + (size % 2)
    assert data_tar, 'data.tar not found in deb'
    files = {}
    with tarfile.open(fileobj=io.BytesIO(data_tar)) as tf:
        for m in tf.getmembers():
            if m.isfile():
                files[m.name.lstrip('./')] = tf.extractfile(m).read()
    return files


def find_deb_parts(files):
    dylib = None
    bundle = {}
    for name, data in files.items():
        if name.endswith('DynamicLibraries/YTKPlus.dylib'):
            dylib = data
        m = re.search(r'(?:^|/)YTKPlus\.bundle/(.+)$', name)
        if m:
            bundle[m.group(1)] = data
    assert dylib, 'YTKPlus.dylib not found in deb'
    assert bundle, 'YTKPlus.bundle not found in deb'
    return dylib, bundle


def load_commands(data):
    n, sz = struct.unpack_from('<II', data, 16)
    off = 32
    cmds = []
    for _ in range(n):
        c, cs = struct.unpack_from('<II', data, off)
        name = None
        if c in (0xc, 0x80000018, 0x8000001f, 0x1c, 0xd):
            no, = struct.unpack_from('<I', data, off + 8)
            name = data[off + no:off + cs].split(b'\0')[0].decode('utf-8', 'replace')
        cmds.append((off, c, cs, name))
        off += cs
    return n, sz, cmds


def patch_executable(data, want_loads, removed_basenames):
    """Weak-ify load commands for removed dylibs; add missing load commands."""
    out = bytearray(data)
    n, sz, cmds = load_commands(bytes(out))
    existing = {name for _, _, _, name in cmds if name}
    for off, c, cs, name in cmds:
        if name and c == 0xc and os.path.basename(name) in removed_basenames:
            struct.pack_into('<I', out, off, 0x80000018)  # LC_LOAD_WEAK_DYLIB
    missing = [p for p in want_loads if p not in existing]
    if missing:
        end = 32 + sz
        blob = b''
        for p in missing:
            name = p.encode() + b'\0'
            cmdsize = (24 + len(name) + 7) & ~7
            blob += struct.pack('<IIIIII', 0x80000018, cmdsize, 24, 2, 0, 0) + name
            blob += b'\0' * (cmdsize - 24 - len(name))
        assert end + len(blob) <= 16384, 'no room for load commands'
        out[end:end + len(blob)] = blob
        struct.pack_into('<II', out, 16, n + len(missing), sz + len(blob))
    return bytes(out), missing


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--base-ipa', required=True)
    ap.add_argument('--deb', required=True)
    ap.add_argument('--addon-dylib', required=True)
    ap.add_argument('--substrate-from', help='IPA to take CydiaSubstrate.framework from if base lacks it')
    ap.add_argument('--version', required=True, help='YouTubePro version, e.g. 1.8.0')
    ap.add_argument('--out', required=True)
    args = ap.parse_args()

    deb_files = parse_deb(args.deb)
    ytk_dylib, bundle = find_deb_parts(deb_files)
    ytk_dylib, patch_counts = patch_binary(ytk_dylib)
    addon = open(args.addon_dylib, 'rb').read()

    zin = zipfile.ZipFile(args.base_ipa)
    base_names = zin.namelist()

    substrate = {}
    if not any(n.startswith(APP + 'Frameworks/CydiaSubstrate.framework/') for n in base_names):
        assert args.substrate_from, 'base lacks CydiaSubstrate and no --substrate-from given'
        zref = zipfile.ZipFile(args.substrate_from)
        substrate = {n: zref.read(n) for n in zref.namelist()
                     if n.startswith(APP + 'Frameworks/CydiaSubstrate.framework/')
                     and not n.endswith('/')}
        assert substrate, 'CydiaSubstrate not found in --substrate-from IPA'

    # Decide what to strip from the base.
    removed_basenames = set()
    strip_prefixes = []
    for name in base_names:
        rel = name[len(APP):] if name.startswith(APP) else None
        if rel is None:
            continue
        parts = rel.split('/')
        if parts[0] == 'Frameworks' and len(parts) == 2 and parts[1].endswith('.dylib'):
            if parts[1] not in KEEP_FRAMEWORK_DYLIBS:
                strip_prefixes.append(name)
                removed_basenames.add(parts[1])
        elif parts[0] in STRIP_APP_BUNDLES:
            strip_prefixes.append(name)
        elif parts[0] == 'PlugIns' and len(parts) > 1 and parts[1] in STRIP_PLUGINS:
            strip_prefixes.append(name)
        elif rel == 'cyan.entitlements':
            strip_prefixes.append(name)
    strip_set = set(strip_prefixes)
    # Dylibs we are about to (re)add must keep their load commands strong-ish;
    # they are weak loads already in previous builds, which is fine.
    removed_basenames.discard('YTKPlus.dylib')
    removed_basenames.discard(ADDON_NAME)

    added = {}
    added[APP + 'Frameworks/YTKPlus.dylib'] = ytk_dylib
    added[APP + 'Frameworks/' + ADDON_NAME] = addon
    added.update(substrate)
    loc_changed = {}
    for rel, data in sorted(bundle.items()):
        m = re.match(r'([\w-]+)\.lproj/Localizable\.strings$', rel)
        if m:
            data, changed = patch_localizable(data, m.group(1))
            loc_changed[m.group(1)] = changed
        added[APP + 'YTKPlus.bundle/' + rel] = data
        added[APP + 'Frameworks/YTKPlus.bundle/' + rel] = data

    youtube_version = None
    with zipfile.ZipFile(args.out, 'w', zipfile.ZIP_DEFLATED, compresslevel=6) as zout:
        for item in zin.infolist():
            n = item.filename
            if n in strip_set or n in added:
                continue
            data = zin.read(n)
            if n == APP + 'YouTube':
                data, missing = patch_executable(
                    data,
                    ['@rpath/YTKPlus.dylib', '@rpath/' + ADDON_NAME],
                    removed_basenames)
                print('added load commands:', missing)
            elif n == APP + 'Info.plist':
                info = plistlib.loads(data)
                youtube_version = info.get('YTPEBaseVersion') or info.get('CFBundleShortVersionString')
                # Keep the real YouTube version recorded, set internal
                # version to the YouTubePro version.
                info['YTPEBaseVersion'] = youtube_version
                info['YTPEModVersion'] = args.version
                info['CFBundleShortVersionString'] = args.version
                info['CFBundleVersion'] = args.version
                info['NSPhotoLibraryAddUsageDescription'] = \
                    'ダウンロードした動画や画像を写真に保存するために使用します。'
                info['UIFileSharingEnabled'] = True
                info['LSSupportsOpeningDocumentsInPlace'] = True
                info.pop('YTPersonalBuild', None)
                data = plistlib.dumps(info, fmt=plistlib.FMT_BINARY)
            zi = zipfile.ZipInfo(n, date_time=item.date_time)
            zi.compress_type = item.compress_type
            zi.external_attr = item.external_attr
            zi.create_system = item.create_system
            zout.writestr(zi, data)
        for n, data in sorted(added.items()):
            zi = zipfile.ZipInfo(n)
            zi.compress_type = zipfile.ZIP_DEFLATED
            zi.external_attr = 0o755 << 16
            zout.writestr(zi, data)

    # ---- verification ----
    z = zipfile.ZipFile(args.out)
    assert z.testzip() is None, 'zip integrity failed'
    names = z.namelist()
    assert len(names) == len(set(names)), 'duplicate entries'
    info = plistlib.loads(z.read(APP + 'Info.plist'))
    assert info['CFBundleShortVersionString'] == args.version
    assert info['CFBundleIdentifier'] == 'com.google.ios.youtube'
    assert 'YTPersonalBuild' not in info
    exe = z.read(APP + 'YouTube')
    _, _, cmds = load_commands(exe)
    loads = [name for _, _, _, name in cmds if name]
    for want in ('@rpath/YTKPlus.dylib', '@rpath/' + ADDON_NAME):
        assert want in loads, f'missing load command {want}'
    dylibs = sorted(n.split('/')[-1] for n in names
                    if n.startswith(APP + 'Frameworks/') and n.endswith('.dylib')
                    and n.count('/') == 3)
    ja = plistlib.loads(z.read(APP + 'YTKPlus.bundle/ja.lproj/Localizable.strings'))
    en = plistlib.loads(z.read(APP + 'YTKPlus.bundle/en.lproj/Localizable.strings'))
    brand_ja = [k for k, v in ja.items() if isinstance(v, str)
                and re.search(r'YTKillerPlus|YTKPlus|iKarwan|ikghd', v)]
    brand_en = [k for k, v in en.items() if isinstance(v, str)
                and re.search(r'YTKillerPlus|YTKPlus|iKarwan|ikghd', v)]
    same_ja_en = [k for k in en if en[k] == ja.get(k)]
    ytk = z.read(APP + 'Frameworks/YTKPlus.dylib')
    report = {
        'out': args.out,
        'size': os.path.getsize(args.out),
        'sha256': hashlib.sha256(open(args.out, 'rb').read()).hexdigest(),
        'version': args.version,
        'youtube_version_recorded': info.get('YTPEBaseVersion'),
        'bundle_id': info['CFBundleIdentifier'],
        'display_name': info.get('CFBundleDisplayName'),
        'framework_dylibs': dylibs,
        'binary_patch_counts': patch_counts,
        'localizable_changed': loc_changed,
        'brand_residual_ja': brand_ja,
        'brand_residual_en': brand_en,
        'ja_en_identical': same_ja_en,
        'license_strings_present': ytk.count(b'license') + ytk.count(b'License'),
        'developer_key_present': b'DEVELOPER' in ytk,
        'credits_key_present': b'CREDITS' in ytk,
        'internal_brand_counts': {
            'YTKPlus': ytk.count(b'YTKPlus'),
            'iKarwan': ytk.count(b'iKarwan'),
            'ikghd': ytk.count(b'ikghd'),
        },
        'stripped_entries': len(strip_set),
    }
    print(json.dumps(report, ensure_ascii=False, indent=2))
    if brand_ja or brand_en:
        print('WARNING: brand residual in localizable strings', file=sys.stderr)


if __name__ == '__main__':
    main()
