#!/usr/bin/env python3
import os,plistlib,zipfile,hashlib,struct
SRC=os.path.expanduser('~/workspace/mark02-recreate/work174/YouTubePro_21.47.6_1.7.4.ipa')
DYLIB=os.path.expanduser('~/workspace/mark02-recreate/work175/YouTubeProDL.dylib')
OUT=os.path.expanduser('~/workspace/mark02-recreate/work175/YouTubePro_21.47.6_1.7.5.ipa')
MOD='1.7.5'
dylib=open(DYLIB,'rb').read()
for needle in [b'speedIndex',b'holdToSpeedIndex',b'PivotBar',b'21.47.6',b'application:openURL:options:']:
    assert needle in dylib, needle
zin=zipfile.ZipFile(SRC)
ytlite='Payload/YouTube.app/Frameworks/YTLite.dylib'
own='Payload/YouTube.app/Frameworks/YouTubeProDL.dylib'
orig_ytlite=hashlib.sha256(zin.read(ytlite)).hexdigest()
def substrate_refs(data):
    if len(data)<32 or data[:4]!=b'\xcf\xfa\xed\xfe': return []
    n,s=struct.unpack_from('<II',data,16); off=32; refs=[]
    for _ in range(n):
        c,cs=struct.unpack_from('<II',data,off)
        if c in (0xc,0x80000018):
            no,=struct.unpack_from('<I',data,off+8)
            name=data[off+no:off+cs].split(b'\0')[0]
            if b'CydiaSubstrate' in name: refs.append(name.decode())
        off+=cs
    return refs
def rpaths(data):
    if len(data)<32 or data[:4]!=b'\xcf\xfa\xed\xfe': return []
    n,s=struct.unpack_from('<II',data,16); off=32; out=[]
    for _ in range(n):
        c,cs=struct.unpack_from('<II',data,off)
        if c==0x8000001c:
            no,=struct.unpack_from('<I',data,off+8)
            out.append(data[off+no:off+cs].split(b'\0')[0])
        off+=cs
    return out
bad=[]; dup_rpath=0
with zipfile.ZipFile(OUT,'w',zipfile.ZIP_DEFLATED) as zout:
    for item in zin.infolist():
        n=item.filename; data=zin.read(n)
        if n==own: data=dylib
        elif n.endswith('.app/Info.plist') or n.endswith('.appex/Info.plist'):
            info=plistlib.loads(data)
            info['CFBundleShortVersionString']=MOD; info['CFBundleVersion']=MOD
            if n.count('/')==2:
                info['YTPEBaseVersion']='21.47.6'; info['YTPEYTPlusVersion']='6.0.1'
                info['YTPEModVersion']=MOD
                info['CFBundleDisplayName']='YouTube'; info['CFBundleName']='YouTube'
            data=plistlib.dumps(info,fmt=plistlib.FMT_BINARY)
        for r in substrate_refs(data):
            if not r.startswith('@rpath/'): bad.append((n,r))
        rp=rpaths(data)
        if len(rp)!=len(set(rp)): dup_rpath+=1
        zi=zipfile.ZipInfo(n,date_time=item.date_time)
        zi.compress_type=item.compress_type; zi.external_attr=item.external_attr
        zi.create_system=item.create_system
        zout.writestr(zi,data)
z=zipfile.ZipFile(OUT); assert z.testzip() is None
print('entries',len(z.namelist()),'dupes',len(z.namelist())-len(set(z.namelist())))
print('YTLite identical',hashlib.sha256(z.read(ytlite)).hexdigest()==orig_ytlite)
print('own dylib replaced',z.read(own)==dylib,'dylib size',len(dylib))
print('bad substrate refs',bad,'dup rpath files',dup_rpath)
info=plistlib.loads(z.read('Payload/YouTube.app/Info.plist'))
print(info['CFBundleShortVersionString'],info['CFBundleVersion'],info.get('CFBundleDisplayName'),
      info.get('YTPEBaseVersion'),info.get('YTPEModVersion'),
      info.get('UIFileSharingEnabled'),info.get('LSSupportsOpeningDocumentsInPlace'),
      info.get('CFBundleExecutable'))
ja=plistlib.loads(z.read('Payload/YouTube.app/YTLite.bundle/ja.lproj/Localizable.strings'))
print('ja Search=',ja.get('Search'),'Queue=',ja.get('Downloads.Queue'))
print(OUT,os.path.getsize(OUT))
print('sha256',hashlib.sha256(open(OUT,'rb').read()).hexdigest())
