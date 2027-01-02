#!/usr/bin/env python3
"""Build YouTubePro IPA (Japanese edition).

Base = official upstream injected IPA (free, MIT-licensed tweak, no license
authentication). Extras (YTABConfig / YTweaks / DontEatMyContent / Gonerino /
YouGroupSettings + CydiaSubstrate) are carried over from the previous
YouTubePro release IPA so auto-update rebuilds are self-contained.
"""
import argparse, hashlib, json, os, plistlib, re, struct, sys, zipfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from verify_addon import verify_addon_bytes

APP = 'Payload/YouTube.app/'
ADDON_NAME = 'YouTubeProAddOn.dylib'
EXTRA_DYLIBS = ['YouGroupSettings.dylib', 'YTABConfig.dylib', 'YTweaks.dylib',
                'DontEatMyContent.dylib', 'Gonerino.dylib',
                # MaxTube extras added in 1.10.0 (YTVideoOverlay first:
                # YTUHD/YouMute reference it). Assets live in
                # extras/maxtube/ until a release IPA carries them, after
                # which the previous-IPA carry-over takes over.
                'YTVideoOverlay.dylib', 'YTUHD.dylib', 'YouMute.dylib',
                'YTGIFBar.dylib']
EXTRA_BUNDLES = ['YouGroupSettings.bundle', 'YTABC.bundle', 'YTWKS.bundle',
                 'DontEatMyContent.bundle', 'Gonerino.bundle',
                 'YTVideoOverlay.bundle', 'YTUHD.bundle', 'YouMute.bundle']
# Non-bundle extra files: (repo path under extras/maxtube/, IPA paths)
EXTRA_FILES = [
    ('YTGIFBar/Pikatchu.gif',
     ['Frameworks/YTGIFBar/Pikatchu.gif', 'YTGIFBar/Pikatchu.gif']),
]
MAXTUBE_ASSETS = os.path.join(os.path.dirname(os.path.abspath(__file__)),
                              '..', 'extras', 'maxtube')

# Japanese additions/fixes for the upstream ja localization.
JA_FIXES = {
    '%@ (auto-translated)': '%@（自動翻訳）',
    'AirPlay Caption Position': 'AirPlayの字幕位置',
    'Where captions sit on the TV. Applies to the next video.':
        'テレビ画面での字幕の位置です。次の動画から反映されます。',
    'Raised': '上寄せ',
    'Hide Speaker Markers on AirPlay': 'AirPlayで話者マーカーを非表示',
    'Removes the >> that auto captions put where the speaker changes.':
        '自動字幕が話者の切り替わりに付ける「>>」を消します。',
    'Thanks': 'ありがとう',
    # Alert button; 閉じる reads naturally in Japanese UI (1.10.7).
    'OK': '閉じる',
    'App Icon': 'アプリアイコン',
    "YouTube's Premium app icons.": 'YouTube Premiumのアプリアイコンです。',
    'Smoother scrolling on ProMotion screens.':
        'ProMotion画面でスクロールが滑らかになります。',
    'Return YouTube Dislike': '低評価数の復活',
    'Liquid Glass': 'リキッドグラス',
    # 1.10.6 translation audit: unify Liquid Glass wording with the
    # 'Liquid Glass' entry above (was left in English in these rows).
    'Liquid Glass Tab Bar': 'リキッドグラスのタブバー',
    'Needs the Liquid Glass tab bar.': 'リキッドグラスのタブバーが必要です。',
    'OLED mode, tabs and Liquid Glass.': 'OLED モード、タブ、リキッドグラス。',
    # 'Thanks' is translated ありがとう above; match it here.
    'Remove Thanks': '「ありがとう」を非表示',
    # Other Remove rows use 非表示, not 削除.
    'Remove Lens': '「Lens」を非表示',
    'Hide the Lens button that shows when you pause a Short.':
        'ショートを一時停止したときに表示される「Lens」ボタンを非表示にします。',
    # Match 'HLS Streams' -> 'HLS ストリーム'.
    'Above 2x may skip in HLS Streams mode.':
        'HLS ストリームモードでは2倍を超えると飛ぶことがあります。',
    ' artwork': ' アートワーク',
    ' thumb': ' サムネイル',
    ' thumbnail': ' サムネイル',
    'Neon': 'ネオン',
    'Paint': 'ペイント',
    'Chrome': 'クローム',
    'Fur': 'ファー',
    'Ink': 'インク',
    'Classic': 'クラシック',
    'Retro TV': 'レトロTV',
    'TV Streams': 'TVストリーム',
    'Icon': 'アイコン',
    # Settings footer format; the version argument is rewritten to the
    # YouTubePro version at runtime by the add-on.
    'YTKACE %@  •  YouTube %@\n%@\n%@  •  iOS %@':
        'YouTubePro %@  •  YouTube %@\n%@\n%@  •  iOS %@',
}


# Extra-tweak bundle localization fixes (binary-plist .strings).
# Japanese display names, upstream/internal names removed from visible
# text, donate/support section labels blanked (rows are hidden at runtime
# by the add-on; GitHub rows stay and are redirected to YouTubePro).
EXTRA_BUNDLE_FIXES = {
    'Gonerino.bundle': {
        'ja': [
            ('Gonerino（ブロック）', 'ブロックフィルター'),
            ('Gonerinoを有効にする', 'ブロックフィルターを有効にする'),
            ('Gonerinoボタンを表示', 'ブロックフィルターボタンを表示'),
            ('起動時にGonerinoのアップデートを確認', '起動時にアップデートを確認'),
            ('Gonerinoの開発を支援', 'ブロックフィルターの開発を支援'),
            ('フィルタリング、ブロックリスト、読み込み／書き出し、サポートの管理',
             'フィルタリング、ブロックリスト、読み込み／書き出しの管理'),
            ('Block Filter', 'ブロックフィルター'),
        ],
        '*': [
            ('Gonerino', 'Block Filter'),
        ],
        'blank_keys': ['Support', 'Discord'],
    },
    'YTABC.bundle': {
        'ja': [
            ('GitHub上のYTABConfigメガスレッドを開きます。各フラグの有効/無効の効果について共有および議論できます。',
             'GitHub上のA/Bテスト設定ページを開きます。各フラグの有効/無効の効果について共有および議論できます。'),
            ('A/B設定を表示するには有効にします', 'A/Bテスト設定を表示するには有効にします'),
            ('A/B settings', 'A/Bテスト設定'),
        ],
        '*': [
            ('YTABConfig', 'A/B settings'),
        ],
        'blank_keys': [],
    },
    'YTWKS.bundle': {
        'ja': [('Extra Tweaks', '追加機能'), ('YTweaks', '追加調整')],
        '*': [('YTweaks', 'Extra Tweaks')], 'blank_keys': []},
    'DontEatMyContent.bundle': {
        'ja': [('Content Keeper', 'コンテンツ保持')],
        '*': [('DontEatMyContent', 'Content Keeper')], 'blank_keys': []},
    'YouGroupSettings.bundle': {'ja': [], '*': [], 'blank_keys': []},
    'YTVideoOverlay.bundle': {
        'ja': [('動画のオーバーレイ', '動画オーバーレイ'),
               ('Video Overlay', '動画オーバーレイ')],
        '*': [('YTVideoOverlay', 'Video Overlay')],
        'blank_keys': [],
    },
    'YTUHD.bundle': {
        'ja': [('ボタンはYTVideoOverlay tweakで設定できます。',
                'ボタンは動画オーバーレイ設定で設定できます。'),
               # Current display name is 高画質解放 (add-on mapping);
               # keep it rather than the generic 高画質設定.
               ('UHD Unlock', '高画質解放')],
        '*': [('YTVideoOverlay tweak', 'Video Overlay settings'),
              ('YTUHD', 'UHD Unlock')],
        'blank_keys': [],
    },
    'YouMute.bundle': {
        'ja': [('Mute Button', 'ミュートボタン')],
        '*': [('YouMute', 'Mute Button')],
        'blank_keys': [],
    },
}


def patch_extra_bundle_strings(data, bundle, lang):
    """Patch a binary-plist Localizable.strings from an extra bundle."""
    fixes = EXTRA_BUNDLE_FIXES.get(bundle)
    if not fixes:
        return data, 0
    try:
        table = plistlib.loads(data)
    except Exception:
        return data, 0
    if not isinstance(table, dict):
        return data, 0
    changed = 0
    for key, value in list(table.items()):
        if not isinstance(value, str):
            continue
        new = value
        for old, repl in fixes.get(lang, []):
            new = new.replace(old, repl)
        if lang != 'ja':
            for old, repl in fixes.get('*', []):
                new = new.replace(old, repl)
        if key in fixes.get('blank_keys', []):
            new = ''
        if new != value:
            table[key] = new
            changed += 1
    if not changed:
        return data, 0
    return plistlib.dumps(table, fmt=plistlib.FMT_BINARY), changed


def parse_strings(data):
    """Parse old-style .strings text into ordered (key, value) pairs."""
    text = data.decode('utf-8')
    pairs = []
    for m in re.finditer(r'"((?:[^"\\]|\\.)*)"\s*=\s*"((?:[^"\\]|\\.)*)"\s*;', text):
        pairs.append((m.group(1), m.group(2)))
    return pairs


def unescape(s):
    return (s.replace('\\n', '\n').replace('\\"', '"').replace('\\\\', '\\'))


def escape(s):
    return (s.replace('\\', '\\\\').replace('"', '\\"').replace('\n', '\\n'))


def patch_localizable(data, lang):
    pairs = parse_strings(data)
    seen = {unescape(k) for k, _ in pairs}
    changed = 0
    out = []
    emitted = set()
    for k, v in pairs:
        key, val = unescape(k), unescape(v)
        # Upstream ships a few identical duplicate keys (8 in 1.3.2);
        # keep the first occurrence only (1.10.6 audit).
        if key in emitted:
            changed += 1
            continue
        emitted.add(key)
        nv = val.replace('YTKACE', 'YouTubePro').replace('itzzace', '夏村洋平')
        if lang == 'ja' and key in JA_FIXES:
            nv = JA_FIXES[key]
        if nv != val:
            changed += 1
        out.append(f'"{escape(key)}" = "{escape(nv)}";')
    if lang == 'ja':
        for key, val in JA_FIXES.items():
            if key not in seen:
                out.append(f'"{escape(key)}" = "{escape(val)}";')
                changed += 1
    return ('\n'.join(out) + '\n').encode('utf-8'), changed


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


def patch_executable(data, want_loads):
    out = bytearray(data)
    n, sz, cmds = load_commands(bytes(out))
    existing = {name for _, _, _, name in cmds if name}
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
    ap.add_argument('--base-ipa', required=True, help='official upstream injected IPA')
    ap.add_argument('--extras-from', required=True,
                    help='previous YouTubePro IPA carrying extras + substrate')
    ap.add_argument('--addon-dylib', required=True)
    ap.add_argument('--version', required=True)
    ap.add_argument('--upstream-version', default='1.2.2',
                    help='upstream tweak version (for the settings footer)')
    ap.add_argument('--out', required=True)
    args = ap.parse_args()

    # Fail fast if the add-on was linked wrong (1.9.4 launch crash:
    # _NSTemporaryDirectory attributed to libSystem by a bad stub).
    addon_bytes = open(args.addon_dylib, 'rb').read()
    link_errors = verify_addon_bytes(addon_bytes)
    if link_errors:
        for e in link_errors:
            print('add-on link check ERROR:', e, file=sys.stderr)
        sys.exit('add-on link check failed; refusing to package')

    zin = zipfile.ZipFile(args.base_ipa)
    zex = zipfile.ZipFile(args.extras_from)
    ex_names = zex.namelist()

    added = {}
    # Extras + substrate from previous release; newly added extras that
    # the previous release does not carry yet come from extras/maxtube/
    # in the repository (1.10.0 MaxTube additions).
    for name in EXTRA_DYLIBS:
        key = APP + 'Frameworks/' + name
        if key in ex_names:
            added[key] = zex.read(key)
        else:
            with open(os.path.join(MAXTUBE_ASSETS, 'Frameworks', name), 'rb') as f:
                added[key] = f.read()
    extra_loc_changed = {}
    for bundle in EXTRA_BUNDLES:
        found = [n for n in ex_names
                 if n.startswith(APP + bundle + '/') and not n.endswith('/')]
        if not found:
            bundle_dir = os.path.join(MAXTUBE_ASSETS, bundle)
            for root, _dirs, files in os.walk(bundle_dir):
                for fn in files:
                    rel = os.path.relpath(os.path.join(root, fn), bundle_dir)
                    found.append(APP + bundle + '/' + rel.replace(os.sep, '/'))
        for n in found:
            if n in ex_names:
                data = zex.read(n)
            else:
                with open(os.path.join(MAXTUBE_ASSETS, n[len(APP):]), 'rb') as f:
                    data = f.read()
            if n.endswith('.lproj/Localizable.strings'):
                lang = re.search(r'/([\w-]+)\.lproj/', n).group(1)
                data, changed = patch_extra_bundle_strings(data, bundle, lang)
                if changed:
                    extra_loc_changed[f'{bundle}:{lang}'] = changed
            added[n] = data
            added[APP + 'Frameworks/' + n[len(APP):]] = data
    for repo_rel, ipa_rels in EXTRA_FILES:
        for rel in ipa_rels:
            key = APP + rel
            if key in ex_names:
                added[key] = zex.read(key)
            else:
                with open(os.path.join(MAXTUBE_ASSETS, repo_rel), 'rb') as f:
                    added[key] = f.read()
    for n in ex_names:
        if n.startswith(APP + 'Frameworks/CydiaSubstrate.framework/') and not n.endswith('/'):
            added[n] = zex.read(n)
    added[APP + 'Frameworks/' + ADDON_NAME] = addon_bytes

    want_loads = ['@rpath/' + n for n in EXTRA_DYLIBS] + ['@rpath/' + ADDON_NAME]
    loc_changed = {}
    youtube_version = None
    with zipfile.ZipFile(args.out, 'w', zipfile.ZIP_DEFLATED, compresslevel=6) as zout:
        for item in zin.infolist():
            n = item.filename
            if n in added:
                continue
            data = zin.read(n)
            if n == APP + 'YouTube':
                data, missing = patch_executable(data, want_loads)
                print('added load commands:', missing)
            elif n == APP + 'Info.plist':
                info = plistlib.loads(data)
                youtube_version = info.get('YTPEBaseVersion') or info.get('CFBundleShortVersionString')
                info['YTPEBaseVersion'] = youtube_version
                info['YTPEModVersion'] = args.version
                info['YTPEUpstreamVersion'] = args.upstream_version
                info['CFBundleShortVersionString'] = args.version
                info['CFBundleVersion'] = args.version
                info['NSPhotoLibraryAddUsageDescription'] = \
                    'ダウンロードした動画や画像を写真に保存するために使用します。'
                info['UIFileSharingEnabled'] = True
                info['LSSupportsOpeningDocumentsInPlace'] = True
                data = plistlib.dumps(info, fmt=plistlib.FMT_BINARY)
            elif n.startswith(APP + 'YTKACE.bundle/') and n.endswith('.lproj/Localizable.strings'):
                lang = re.search(r'/([\w-]+)\.lproj/', n).group(1)
                data, changed = patch_localizable(data, lang)
                loc_changed[lang] = changed
            elif n == APP + 'PlugIns/OpenInYTKACE.appex/Info.plist':
                info = plistlib.loads(data)
                info['CFBundleDisplayName'] = 'YouTubeProで開く'
                data = plistlib.dumps(info, fmt=plistlib.FMT_BINARY)
            elif n == APP + 'PlugIns/OpenInYTKACE.appex/_locales/en/messages.json':
                # Only locale shipped; localize the visible name and
                # description too (was 'Open in YouTubePro' in English).
                msg = json.loads(data)
                ja_messages = {
                    'extension_name': 'YouTubeProで開く',
                    'extension_description': 'YouTubeのリンクをアプリで開きます。',
                }
                for key, v in msg.items():
                    if isinstance(v, dict) and 'message' in v:
                        v['message'] = ja_messages.get(
                            key, v['message'].replace('YTKACE', 'YouTubePro'))
                data = json.dumps(msg, ensure_ascii=False, indent=4).encode()
            elif n == APP + 'PlugIns/OpenInYTKACE.appex/popup.html':
                data = data.replace(b'YouTube links open in the app.',
                                    'YouTubeのリンクをアプリで開きます。'.encode())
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
    exe = z.read(APP + 'YouTube')
    _, _, cmds = load_commands(exe)
    loads = [name for _, _, _, name in cmds if name]
    for want in want_loads + ['@rpath/YTKACE.dylib']:
        assert want in loads, f'missing load command {want}'
    dylibs = sorted(n.split('/')[-1] for n in names
                    if n.startswith(APP + 'Frameworks/') and n.endswith('.dylib')
                    and n.count('/') == 3)
    ja_pairs = parse_strings(z.read(APP + 'YTKACE.bundle/ja.lproj/Localizable.strings'))
    from collections import Counter
    ja_dup_keys = sorted(k for k, c in Counter(
        unescape(k) for k, _ in ja_pairs).items() if c > 1)
    ja = dict((unescape(k), unescape(v)) for k, v in ja_pairs)
    en = dict((unescape(k), unescape(v)) for k, v in
              parse_strings(z.read(APP + 'YTKACE.bundle/en.lproj/Localizable.strings')))
    brand_ja = [k for k, v in ja.items() if 'YTKACE' in v or 'itzzace' in v]
    missing_ja = [k for k in en if k not in ja]
    same = [k for k in en if en[k] == ja.get(k)]
    ytk = z.read(APP + 'Frameworks/YTKACE.dylib')
    addon = z.read(APP + 'Frameworks/' + ADDON_NAME)
    extra_ja_residual = {}
    for bundle in EXTRA_BUNDLES:
        try:
            table = plistlib.loads(z.read(
                APP + bundle + '/ja.lproj/Localizable.strings'))
        except Exception:
            continue
        hits = [k for k, v in table.items() if isinstance(v, str) and
                any(x in v for x in ('Gonerino', 'YTABConfig', 'YTweaks',
                                      'DontEatMyContent', 'YTKACE', 'itzzace',
                                      'Block Filter', 'A/B settings',
                                      'Content Keeper', 'Video Overlay',
                                      'UHD Unlock', 'Mute Button',
                                      'Extra Tweaks'))]
        if hits:
            extra_ja_residual[bundle] = hits
    report = {
        'out': args.out,
        'size': os.path.getsize(args.out),
        'sha256': hashlib.sha256(open(args.out, 'rb').read()).hexdigest(),
        'version': args.version,
        'youtube_version_recorded': info.get('YTPEBaseVersion'),
        'bundle_id': info['CFBundleIdentifier'],
        'display_name': info.get('CFBundleDisplayName'),
        'framework_dylibs': dylibs,
        'localizable_changed': loc_changed,
        'ja_keys': len(ja), 'en_keys': len(en),
        'ja_duplicate_keys': ja_dup_keys,
        'missing_ja': missing_ja,
        'ja_en_identical': same,
        'brand_residual_ja_values': brand_ja,
        'internal_brand_counts': {'YTKACE': ytk.count(b'YTKACE'),
                                  'itzzace': ytk.count(b'itzzace')},
        'license_gate_strings': ytk.count(b'license key') + ytk.count(b'License Key')
                                + ytk.count(b'activation'),
        'extra_localizable_changed': extra_loc_changed,
        'extra_ja_brand_residual': extra_ja_residual,
        'addon_link_check_errors': verify_addon_bytes(addon),
        'addon_github_redirect': b'github.com/d51youkun/YouTubePro' in addon,
        'addon_speed_10x': b'YTVarispeedSwitchControllerImpl' in addon
                           and b'maximumPlaybackRate' in addon,
        # Presets are rewritten on the granular config only. The view
        # model's same-named options array holds YTIRenderer objects;
        # hooking it (1.9.4/1.9.5) broke sheet presentation, so its
        # absence from the add-on is part of the check.
        'addon_speed_presets': b'defaultPlaybackRateOptionsArray' in addon
                               and b'YTIGranularVariableSpeedConfig' in addon
                               and b'YTIGranularVariableSpeedConfig_PlaybackRateOption' in addon
                               and b'YTIPlaybackRateSelectorMenuSheetViewModel' not in addon
                               and b'defaultPlaybackRateChipLabelsArray' not in addon,
        'addon_dynamic_island_hold': b'MPNowPlayingInfoCenter' in addon
                                     and b'setNowPlayingInfo:' in addon,
        'addon_seed192': b'YTP.Seeded192' in addon
                         and b'YTKACE.Preference.Downloads.SaveLocation' in addon
                         and b'YTKACE.Preference.Shorts.RemixHidden' in addon
                         and b'YTKACE.Preference.Ads.PremiumPromosHidden' in addon,
        'addon_seed1100_captions_reset': b'YTP.Seeded1100' in addon
                         and b'YTKACE.Preference.Playback.CaptionsMode' in addon
                         and b'YTKACE.Preference.Playback.CaptionLanguage' in addon
                         and b'YTKACE.State.CaptionsUserOff' in addon,
        'addon_all_settings_export': b'__YouTubeProSettingsVersion' in addon
                         and b'persistentDomainNames' in addon
                         and b'initWithSuiteName:' in addon,
        # 1.10.7: plist export/import limited to allow-listed domains
        # and tweak keys, secret filtering recursive; English tweak
        # display names mapped to Japanese in the add-on.
        'addon_plist_safety': b'com.google.ios.youtube' in addon
                         and b'ytkace' in addon and b'gonerino' in addon
                         and b'audiofolder' in addon
                         and b'Block Filter' in addon
                         and 'ブロックフィルター'.encode() in addon
                         and '高画質解放'.encode() in addon
                         and '追加機能'.encode() in addon
                         and '閉じる'.encode() in addon,
        'maxtube_extras_present': all(
            APP + 'Frameworks/' + n in names for n in
            ('YTVideoOverlay.dylib', 'YTUHD.dylib', 'YouMute.dylib',
             'YTGIFBar.dylib'))
            and APP + 'Frameworks/YTGIFBar/Pikatchu.gif' in names,
        'addon_native_settings_brand': b'YTSettingsSectionItem' in addon
                                       and b'itemWithTitle:titleDescription:' in addon,
        # 1.10.3: audio goes to a chosen Files folder as pure m4a,
        # never Photos / artwork-video conversion; bookmark keys are
        # excluded from plist export/import.
        'addon_audio_folder': b'YTP.AudioFolderBookmark' in addon
                              and b'resolveAudioDestinationFromView:then:' in addon
                              and b'saveCompletedURL:job:extension:' in addon
                              and b'prepareForPhotosJob:destination:then:' in addon
                              and b'public.folder' in addon
                              and '音声フォルダ'.encode() in addon
                              and b'YTP.Seeded1103' in addon
                              and b'YTP.AudioFolderPath' in addon
                              and b'YTP.AudioFolderResolveOpt' in addon
                              and '.YouTubePro-probe-'.encode() in addon
                              and 'フォルダへ保存しました'.encode() in addon,
        'addon_photos_format_filter': b'YTKACEStreamResolver' in addon
                                      and b'optionsFromPlayerResponse:' in addon
                                      and b'av01' in addon
                                      and b'opus' in addon,
        'photo_add_usage_description': bool(
            info.get('NSPhotoLibraryAddUsageDescription')),
        'upstream_version_recorded': info.get('YTPEUpstreamVersion'),
    }
    print(json.dumps(report, ensure_ascii=False, indent=2))
    if brand_ja or missing_ja:
        print('WARNING: ja residual/missing', file=sys.stderr)


if __name__ == '__main__':
    main()
