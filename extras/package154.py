#!/usr/bin/env python3
import os, plistlib, re, struct, zipfile, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
BASE=os.path.expanduser('~/workspace/mark02-recreate/yt-21.50.4.ipa')
DONOR=os.path.expanduser('~/workspace/mark02-recreate/yt-latest-user.ipa')
OUT='YouTubePro_21.50.4_5.2.2.ipa'; MOD='1.5.4'
EXCLUDE={'YouShare.dylib','YouLoop.dylib','YouMute.dylib','YTLocalQueue.dylib','YTGIFBar.dylib','LowContrastMode.dylib','DontEatMyContent.dylib','YTABConfig.dylib','YTweaks.dylib','MaxTubeExtras.dylib','YouTubeDislikesReturn.dylib','VolumeBoostYT.dylib','YouPiP.dylib','YouSpeed.dylib'}
LC_RPATH=0x8000001c
def cmds(ba):
    n,s=struct.unpack_from('<II',ba,16); out=[]; off=32
    for _ in range(n):
        c,cs=struct.unpack_from('<II',ba,off); out.append((off,c,cs)); off+=cs
    return n,s,out
def cmd_name(ba,off,cs):
    no,=struct.unpack_from('<I',ba,off+8); return bytes(ba[off+no:off+cs]).split(b'\0')[0]
def remove_cmds(ba,drops):
    if not drops: return ba
    n,s,lst=cmds(ba); end=32+s
    keep=b''.join(bytes(ba[o:o+cs]) for o,c,cs in lst if o not in drops)
    rem=sum(cs for o,c,cs in lst if o in drops)
    ba[32:end]=keep+b'\0'*rem
    struct.pack_into('<II',ba,16,n-len(drops),s-rem); return ba
def dedupe(data):
    if len(data)<32 or data[:4]!=b'\xcf\xfa\xed\xfe': return data,0
    ba=bytearray(data); seen=set(); drop=set()
    for off,c,cs in cmds(ba)[2]:
        if c==LC_RPATH:
            p=cmd_name(ba,off,cs)
            if p in seen: drop.add(off)
            seen.add(p)
    return bytes(remove_cmds(ba,drop)),len(drop)
def header_space(ba):
    n,s,lst=cmds(ba); end=32+s; limit=None
    for off,c,cs in lst:
        if c==0x19:
            nsects,=struct.unpack_from('<I',ba,off+64); so=off+72
            for i in range(nsects):
                foff,=struct.unpack_from('<I',ba,so+48)
                if foff>end: limit=foff if limit is None else min(limit,foff)
                so+=80
    return end,limit
def add_loads(data,paths):
    ba=bytearray(data); existing={cmd_name(ba,o,cs) for o,c,cs in cmds(ba)[2] if c in (0x0c,0x80000018,0x18)}
    for p in paths:
        pb=p.encode()
        if pb in existing: continue
        n,s,lst=cmds(ba); end,limit=header_space(ba)
        path=pb+b'\0'; cs=24+((len(path)+7)//8)*8
        assert limit is None or end+cs<=limit, (p,end,cs,limit)
        ba[end:end+cs]=struct.pack('<IIIIII',0x80000018,cs,24,2,0,0)+path.ljust(cs-24,b'\0')
        struct.pack_into('<II',ba,16,n+1,s+cs)
    return bytes(ba)
# translations
src=open('Translations.m').read()
pairs=re.findall(r'@"((?:[^"\\]|\\.)*)"\s*:\s*@"((?:[^"\\]|\\.)*)"',src)
def unesc(x): return x.encode().decode('unicode_escape').encode('latin1').decode('utf-8','replace')
TRANS={unesc(k):unesc(v) for k,v in pairs}
def rebrand(t):
    if not isinstance(t,str): return t
    for a,b in [('YouTube Plus','YouTubePro'),('YouTubePlus','YouTubePro'),('YTPlus','YouTubePro'),('MaxTube','YouTubePro'),('Dayanch96','夏村洋平'),('dayanch96','夏村洋平'),('dvntm0','夏村洋平'),('dvntm','夏村洋平'),('Mark02-2012','夏村洋平')]:
        t=t.replace(a,b)
    return t
def patch_strings(data,ja):
    try: d=plistlib.loads(data)
    except Exception: return data
    if not isinstance(d,dict): return data
    out={}
    for k,v in d.items():
        nv=rebrand(TRANS.get(k,v) if ja else v)
        # keep original value if format specifiers would change
        if isinstance(v,str) and isinstance(nv,str) and re.findall(r'%[@df]',v)!=re.findall(r'%[@df]',nv): nv=v
        out[k]=nv
    if out==d: return data  # untouched: keep original bytes/format
    patched=plistlib.dumps(out,fmt=plistlib.FMT_BINARY)
    try:
        assert plistlib.loads(patched)==out
    except Exception:
        return data
    return patched

TWEAK_BUNDLES=['YTLite.bundle','RYD.bundle','Gonerino.bundle','DontEatMyContent.bundle','MaxTubeExtras.bundle','YTABC.bundle','YTUHD.bundle','YTVideoOverlay.bundle','YTWKS.bundle','YouChooseQuality.bundle','YouGetCaption.bundle','YouGroupSettings.bundle','YouPiP.bundle','YouQuality.bundle','YouSpeed.bundle']
donor=zipfile.ZipFile(DONOR); base=zipfile.ZipFile(BASE)
extras=open('YouTubeProExtras.dylib','rb').read()
copy={}; loads=[]
for item in donor.infolist():
    n=item.filename
    if '/Frameworks/' in n and not n.endswith('/'):
        fn=n.split('/')[-1]
        if fn in EXCLUDE: continue
        if 'widevine' in n: continue
        copy[n]=donor.read(n)
        if fn.endswith('.dylib'): loads.append('@rpath/'+fn)
    elif any(('/'+b+'/') in n for b in TWEAK_BUNDLES) and not n.endswith('/'):
        data=donor.read(n)
        if n.endswith('Localizable.strings'):
            ja='/ja.lproj/' in n and 'YTLite.bundle/' in n
            data=patch_strings(data,ja)
        copy[n]=data
    elif 'OpenYoutubeSafariExtension.appex/' in n and not n.endswith('/'):
        copy[n]=donor.read(n)
loads.append('@rpath/YouTubeProExtras.dylib')
print('loads',loads)
total=0
with zipfile.ZipFile(OUT,'w',zipfile.ZIP_DEFLATED) as z:
    for item in base.infolist():
        n=item.filename; data=base.read(n)
        if n=='Payload/YouTube.app/YouTube': data=add_loads(data,loads)
        elif n.endswith('.app/Info.plist') or n.endswith('.appex/Info.plist'):
            info=plistlib.loads(data)
            info['CFBundleShortVersionString']=MOD; info['CFBundleVersion']=MOD
            if n.count('/')==2:
                info['YTPEBaseVersion']='21.50.4'; info['YTPEYTPlusVersion']='5.2.2'; info['YTPEModVersion']=MOD
                info['NSPhotoLibraryAddUsageDescription']='This lets YouTubePro save downloaded videos to your photo library.'
                info['NSSupportsLiveActivities']=False
            data=plistlib.dumps(info,fmt=plistlib.FMT_BINARY)
        data,d=dedupe(data); total+=d
        zi=zipfile.ZipInfo(n,date_time=item.date_time); zi.compress_type=item.compress_type; zi.external_attr=item.external_attr; zi.create_system=item.create_system
        z.writestr(zi,data)
    for n,data in copy.items():
        data,d=dedupe(data); total+=d
        zi=zipfile.ZipInfo(n); zi.compress_type=zipfile.ZIP_DEFLATED; zi.external_attr=0o755<<16; zi.create_system=3
        z.writestr(zi,data)
    extras,d=dedupe(extras); total+=d
    zi=zipfile.ZipInfo('Payload/YouTube.app/Frameworks/YouTubeProExtras.dylib'); zi.compress_type=zipfile.ZIP_DEFLATED; zi.external_attr=0o755<<16; zi.create_system=3
    z.writestr(zi,extras)
print(OUT,os.path.getsize(OUT),'deduped',total)
