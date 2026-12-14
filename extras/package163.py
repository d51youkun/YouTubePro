#!/usr/bin/env python3
"""YouTubePro 1.6.3: source-built YTLite (settings section restored in
grouped UI + Japanese tweak labels) into user base IPA, plus ja bundle
strings for bundled tweaks and branding string patches."""
import os, plistlib, struct, zipfile, hashlib
import importlib.util
spec = importlib.util.spec_from_file_location('p156', os.path.expanduser('~/workspace/mark02-recreate/work156/package156.py'))
p156 = importlib.util.module_from_spec(spec)
os.chdir(os.path.expanduser('~/workspace/mark02-recreate/work156'))
spec.loader.exec_module(p156)

SRC = os.path.expanduser('~/workspace/mark02-recreate/yt-latest-user.ipa')
DYLIB = os.path.expanduser('~/workspace/mark02-recreate/work163/YTLite.dylib')
OUT = os.path.expanduser('~/workspace/mark02-recreate/work163/YouTubePro_21.24.3_1.6.3.ipa')
MOD = '1.6.3'
OLD = b'/Library/Frameworks/CydiaSubstrate.framework/CydiaSubstrate'
NEW = b'@rpath/CydiaSubstrate.framework/CydiaSubstrate'

def macho_slices(data):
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

# ---- Japanese bundle strings ----
GONERINO_JA = {
 "Save your block lists and preferences": "ブロックリストと設定を保存",
 "Support Gonerino development": "Gonerinoの開発を支援",
 "Cancel": "キャンセル",
 "Could not read the video for this item": "この項目の動画を読み取れませんでした",
 "Donate": "寄付",
 "Delete Channel": "チャンネルを削除",
 "Blocked %@": "ブロック済み %@",
 "Enter the channel name to block": "ブロックするチャンネル名を入力",
 "Blocked video: %@": "ブロック済み動画: %@",
 "blocked channel": "ブロック済みチャンネル",
 "Blocked Videos": "ブロック済み動画",
 "Block 'People also watched'": "「他の人はこちらも視聴」をブロック",
 "GitHub": "GitHub",
 "Show Gonerino Button": "Gonerinoボタンを表示",
 "blocked word": "ブロック済みワード",
 "Channel Name": "チャンネル名",
 "Manage filtering, block lists, import/export, and support": "フィルタリング、ブロックリスト、読み込み／書き出し、サポートの管理",
 "Export cancelled": "書き出しをキャンセルしました",
 "Remove blocked content from YouTube feeds": "YouTubeフィードからブロック済みコンテンツを削除",
 "blocked channels": "ブロック済みチャンネル",
 "Delete": "削除",
 "Could not block this channel": "このチャンネルをブロックできませんでした",
 "Are you sure you want to delete '%@'?": "「%@」を削除しますか？",
 "No blocked videos": "ブロック済み動画はありません",
 "Search words": "ワードを検索",
 "Add Word": "ワードを追加",
 "Export Settings": "設定を書き出す",
 "Settings imported successfully": "設定を読み込みました",
 "blocked video": "ブロック済み動画",
 "Delete Word": "ワードを削除",
 "Import cancelled": "読み込みをキャンセルしました",
 "Remove this recommendation section": "このおすすめセクションを削除",
 "Block channel": "チャンネルをブロック",
 "Block 'You might also like'": "「こちらもおすすめ」をブロック",
 "Blocked Channels": "ブロック済みチャンネル",
 "Discord": "Discord",
 "Version": "バージョン",
 "Block video": "動画をブロック",
 "Settings export failed": "設定の書き出しに失敗しました",
 "Display the quick toggle in the top navigation bar": "上部ナビゲーションバーにクイック切り替えを表示",
 "Support": "サポート",
 "Check for Gonerino updates on launch": "起動時にGonerinoのアップデートを確認",
 "Add": "追加",
 "View source code and report issues": "ソースコードと問題報告",
 "Enter a word or phrase to block": "ブロックするワードやフレーズを入力",
 "Restore your block lists and preferences": "ブロックリストと設定を復元",
 "Add Channel": "チャンネルを追加",
 "Could not read a valid channel for this video": "この動画の有効なチャンネルを読み取れませんでした",
 "Could not read the channel for this video": "この動画のチャンネルを読み取れませんでした",
 "Words": "ワード",
 "Videos": "動画",
 "blocked videos": "ブロック済み動画",
 "Unknown Channel": "不明なチャンネル",
 "disabled": "無効",
 "blocked words": "ブロック済みワード",
 "Filtering": "フィルタリング",
 "Search videos": "動画を検索",
 "Could not create settings file": "設定ファイルを作成できませんでした",
 "Import Settings": "設定を読み込む",
 "Settings exported successfully": "設定を書き出しました",
 "Donate on Ko-fi": "Ko-fiで寄付",
 "Search channels": "チャンネルを検索",
 "Block a new channel": "新しいチャンネルをブロック",
 "Invalid settings file format": "設定ファイルの形式が正しくありません",
 "Settings": "設定",
 "Check for Updates": "アップデートを確認",
 "Blocked Content": "ブロック済みコンテンツ",
 "Block a new word or phrase": "新しいワードやフレーズをブロック",
 "Channels": "チャンネル",
 "About": "情報",
 "Delete Video": "動画を削除",
 "Enable Gonerino": "Gonerinoを有効にする",
 "Blocked Words": "ブロック済みワード",
 "Gonerino": "Gonerino（ブロック）",
 "Word or phrase": "ワードまたはフレーズ",
 "enabled": "有効",
 "Could not block this video": "この動画をブロックできませんでした",
}
YCQ_JA = {
 "QUALITY_FOR_SCENARIO_0_SHORT": "Wi-Fi",
 "TWEAK_DESC": "各場面で選んだ画質と一致、または最も近い画質を自動で選択します。",
 "QUALITY_FOR_SCENARIO_1_SHORT": "モバイルデータ",
 "QUALITY_FOR_SCENARIO_0": "Wi-Fi時の画質",
 "QUALITY_FOR_SCENARIO_2_SHORT": "Wi-Fi＋AirPlay",
 "QUALITY_FOR_SCENARIO_1": "モバイルデータ時の画質",
 "QUALITY_FOR_SCENARIO_3_SHORT": "モバイルデータ＋AirPlay",
 "QUALITY_FOR_SCENARIO_2": "Wi-Fi＋AirPlay時の画質",
 "QUALITY_FOR_SCENARIO_4_SHORT": "低電力モード",
 "QUALITY_FOR_SCENARIO_3": "モバイルデータ＋AirPlay時の画質",
 "ENABLED": "有効",
 "QUALITY_FOR_SCENARIO_4": "低電力モード時の画質",
}
# bundle -> {key: ja} applied to ja.lproj (created if missing)
JA_OVERRIDES = {
 'Gonerino.bundle': GONERINO_JA,
 'YouChooseQuality.bundle': YCQ_JA,
 'MaxTubeExtras.bundle': {'MAXTUBE EXTRAS': 'YouTubePro'},
 'YouGroupSettings.bundle': {'TWEAKS': '調整'},
 'YouPiP.bundle': {'SETTINGS_TITLE': 'PiP再生'},
 'DontEatMyContent.bundle': {'SETTINGS_TITLE': 'コンテンツ保持', 'VERSION': 'バージョン', 'ABOUT': '情報'},
 'RYD.bundle': {'SETTINGS_TITLE': '低評価数を表示'},
}
# also patch en.lproj headers so fallback locale is branded too
EN_OVERRIDES = {
 'MaxTubeExtras.bundle': {'MAXTUBE EXTRAS': 'YouTubePro'},
 'YouGroupSettings.bundle': {'TWEAKS': '調整'},
}

def patch_bundle_strings(data, overrides):
    try:
        d = plistlib.loads(data)
        if not isinstance(d, dict): d = {}
    except Exception:
        d = {}
    d.update(overrides)
    return plistlib.dumps(d, fmt=plistlib.FMT_BINARY)

# ---- binary string patches (same byte length, space padded) ----
BIN_PATCHES = [
 (b'YTLowContrastMode v1.8.5 by Mark02-2012', '低コントラスト v1.8.5 by 夏村'),
 (b'YTLocalQueue v1.0.0 by Mark02-2012', 'キュー v1.0.0 by 夏村洋平'),
 (b'YTPlaybackFix v1.2b1 by Mark02-2012', '再生修正 v1.2b1 by 夏村洋平'),
 (b'MaxTube Extras', 'YouTubePro'),
]
def patch_bin_strings(data):
    count = 0
    for old, new_s in BIN_PATCHES:
        new = new_s.encode('utf-8')
        assert len(new) <= len(old), (old, new)
        new = new.ljust(len(old), b' ')
        c = data.count(old)
        if c:
            data = data.replace(old, new)
            count += c
    return data, count

def main():
    new_dylib, fixed = fix_substrate(open(DYLIB,'rb').read())
    print('YTLite.dylib substrate fix count', fixed, substrate_refs(new_dylib))
    assert substrate_refs(new_dylib) == [NEW.decode()]
    # sanity: new hooks present
    for s in (b'orderedCategories', b'YTSettingsGroupData', '低コントラスト'.encode('utf-16-le')):
        assert s in new_dylib, s
    print('new dylib hooks/labels present')

    zin = zipfile.ZipFile(SRC)
    names = set(zin.namelist())
    total = 0; bad = []; checked = 0; binpatched = 0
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
            else:
                for bundle, ov in JA_OVERRIDES.items():
                    if n.endswith(f'{bundle}/ja.lproj/Localizable.strings'):
                        data = patch_bundle_strings(data, ov)
                        print('ja patched', n)
                for bundle, ov in EN_OVERRIDES.items():
                    if n.endswith(f'{bundle}/en.lproj/Localizable.strings'):
                        data = patch_bundle_strings(data, ov)
                        print('en patched', n)
            if n.endswith('.dylib'):
                data, c = patch_bin_strings(data)
                if c: print('bin string patched', n, c); binpatched += c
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
            data, f = fix_substrate(data)
            if f: print('fixed substrate ref in', n, f)
            data, d = p156.dedupe_rpaths(data)
            total += d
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
        # add missing ja.lproj files
        for bundle, ov in JA_OVERRIDES.items():
            path = f'Payload/YouTube.app/{bundle}/ja.lproj/Localizable.strings'
            if path not in names:
                data = plistlib.dumps(ov, fmt=plistlib.FMT_BINARY)
                zi = zipfile.ZipInfo(path)
                zi.compress_type = zipfile.ZIP_DEFLATED
                zi.external_attr = 0o644 << 16
                zi.create_system = 3
                zout.writestr(zi, data)
                print('ja added', path)
    print('substrate-ref files checked', checked, 'bad', bad, 'binpatched', binpatched)
    assert not bad
    z = zipfile.ZipFile(OUT)
    assert z.testzip() is None
    print('entries', len(z.namelist()), 'dupes', len(z.namelist())-len(set(z.namelist())))
    print(OUT, os.path.getsize(OUT), 'deduped rpaths', total)
    print('sha256', hashlib.sha256(open(OUT,'rb').read()).hexdigest())

if __name__ == '__main__':
    main()
