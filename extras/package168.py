#!/usr/bin/env python3
"""YouTubePro 1.6.8: original MaxTube IPA (YTLite 5.2.2 subscription-disabled)
untouched; only add YouTubeProDL.dylib (landscape download manager replacing
offline-save), version 1.6.8 in plist / 21.24.3 declared in process."""
import os, plistlib, struct, zipfile, hashlib
SRC=os.path.expanduser('~/workspace/mark02-recreate/yt-latest-user.ipa')
DYLIB=os.path.expanduser('~/workspace/mark02-recreate/work168/YouTubeProDL.dylib')
OUT=os.path.expanduser('~/workspace/mark02-recreate/work168/YouTubePro_21.24.3_1.6.8.ipa')
MOD='1.6.8'; EXE='Payload/YouTube.app/YouTube'
ENTRY='Payload/YouTube.app/Frameworks/YouTubeProDL.dylib'
LOAD=b'@rpath/YouTubeProDL.dylib'
def cmds(ba):
    n,s=struct.unpack_from('<II',ba,16); out=[]; off=32
    for _ in range(n):
        c,cs=struct.unpack_from('<II',ba,off); out.append((off,c,cs)); off+=cs
    return n,s,out
def cmd_name(ba,off,cs):
    no,=struct.unpack_from('<I',ba,off+8)
    return bytes(ba[off+no:off+cs]).split(b'\0')[0]
def substrate_refs(data):
    if len(data)<32 or data[:4]!=b'\xcf\xfa\xed\xfe': return []
    ba=bytearray(data); refs=[]
    for off,c,cs in cmds(ba)[2]:
        if c in (0xc,0x80000018):
            n=cmd_name(ba,off,cs)
            if b'CydiaSubstrate' in n: refs.append(n.decode())
    return refs
def rpaths(data):
    if len(data)<32 or data[:4]!=b'\xcf\xfa\xed\xfe': return []
    ba=bytearray(data)
    return [cmd_name(ba,o,cs) for o,c,cs in cmds(ba)[2] if c==0x8000001c]
def patch_exe(data):
    ba=bytearray(data)
    for off,c,cs in cmds(ba)[2]:
        if c in (0xc,0x80000018) and cmd_name(ba,off,cs)==LOAD: return bytes(ba)
    n,s,lst=cmds(ba); minoff=None
    for off,c,cs in lst:
        if c==0x19:
            fo,fs=struct.unpack_from('<QQ',ba,off+40)
            if fs>0 and fo>0: minoff=fo if minoff is None else min(minoff,fo)
    off=32+s; path=LOAD+b'\0'; cs=24+((len(path)+7)//8)*8
    assert off+cs<=minoff, (off,cs,minoff)
    ba[off:off+cs]=struct.pack('<IIIIII',0x80000018,cs,24,2,0,0)+path.ljust(cs-24,b'\0')
    struct.pack_into('<II',ba,16,n+1,s+cs)
    return bytes(ba)
def main():
    dylib=open(DYLIB,'rb').read()
    assert not substrate_refs(dylib), substrate_refs(dylib)
    assert b'id.ui.add_to.offline.button' in dylib
    assert 'ダウンロードマネージャ'.encode('utf-16-le') in dylib
    assert b'YTPGlassBar' in dylib
    assert b'application:openURL:options:' in dylib
    assert b'YTAppDelegate' in dylib
    assert b'UIGlassContainerEffect' in dylib
    assert b'capsuleConfiguration' in dylib
    assert b'setCornerConfiguration:' in dylib
    zin=zipfile.ZipFile(SRC)
    orig_ytlite=hashlib.sha256(zin.read('Payload/YouTube.app/Frameworks/YTLite.dylib')).hexdigest()
    checked=0; bad=[]; dup=0
    with zipfile.ZipFile(OUT,'w',zipfile.ZIP_DEFLATED) as zout:
        for item in zin.infolist():
            n=item.filename; data=zin.read(n)
            if n==EXE: data=patch_exe(data)
            elif n.endswith('.app/Info.plist') or n.endswith('.appex/Info.plist'):
                info=plistlib.loads(data)
                info['CFBundleShortVersionString']=MOD; info['CFBundleVersion']=MOD
                if n.count('/')==2:
                    info['YTPEBaseVersion']='21.24.3'; info['YTPEYTPlusVersion']='5.2.2'; info['YTPEModVersion']=MOD
                    info['CFBundleDisplayName']='YouTube'; info['CFBundleName']='YouTube'
                    info['NSPhotoLibraryAddUsageDescription']='This lets YouTubePro save downloaded videos to your photo library.'
                    info['UIFileSharingEnabled']=True; info['LSSupportsOpeningDocumentsInPlace']=True
                data=plistlib.dumps(info,fmt=plistlib.FMT_BINARY)
            refs=substrate_refs(data)
            if refs:
                checked+=1
                for r in refs:
                    if r!='@rpath/CydiaSubstrate.framework/CydiaSubstrate': bad.append((n,r))
            rp=rpaths(data)
            if len(rp)!=len(set(rp)): dup+=1; print('dup rpath',n,rp)
            zi=zipfile.ZipInfo(n,date_time=item.date_time)
            zi.compress_type=item.compress_type; zi.external_attr=item.external_attr; zi.create_system=item.create_system
            zout.writestr(zi,data)
        zi=zipfile.ZipInfo(ENTRY); zi.compress_type=zipfile.ZIP_DEFLATED; zi.external_attr=0o755<<16; zi.create_system=3
        zout.writestr(zi,dylib)
    z=zipfile.ZipFile(OUT); assert z.testzip() is None
    new_ytlite=hashlib.sha256(z.read('Payload/YouTube.app/Frameworks/YTLite.dylib')).hexdigest()
    print('YTLite identical:',orig_ytlite==new_ytlite,orig_ytlite)
    assert orig_ytlite==new_ytlite
    print('entries',len(z.namelist()),'dupes',len(z.namelist())-len(set(z.namelist())))
    print('substrate files',checked,'bad',bad,'dup-rpath files',dup)
    assert not bad
    info=plistlib.loads(z.read('Payload/YouTube.app/Info.plist'))
    print(info['CFBundleShortVersionString'],info.get('CFBundleDisplayName'),info.get('CFBundleName'),info.get('UIFileSharingEnabled'),info.get('LSSupportsOpeningDocumentsInPlace'))
    assert info['UIFileSharingEnabled'] and info['LSSupportsOpeningDocumentsInPlace']
    assert info['CFBundleDisplayName']=='YouTube' and info['CFBundleName']=='YouTube'
    print(OUT,os.path.getsize(OUT))
    print('sha256',hashlib.sha256(open(OUT,'rb').read()).hexdigest())
if __name__=='__main__': main()
