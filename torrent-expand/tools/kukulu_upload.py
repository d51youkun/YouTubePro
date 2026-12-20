import re, json, sys, urllib.request, urllib.parse, http.cookiejar, os

BASE='https://d.kuku.lu'
FILE=sys.argv[1]
NAME=os.path.basename(FILE)
SIZE=os.path.getsize(FILE)

cj=http.cookiejar.CookieJar()
op=urllib.request.build_opener(urllib.request.HTTPCookieProcessor(cj))
op.addheaders=[('User-Agent','Mozilla/5.0 (iPad; CPU OS 18_0 like Mac OS X) AppleWebKit/605.1.15')]

def post(url, data):
    body=urllib.parse.urlencode(data).encode()
    req=urllib.request.Request(url, data=body, headers={'Content-Type':'application/x-www-form-urlencoded'})
    with op.open(req, timeout=120) as r:
        return r.read().decode('utf-8','replace')

html=op.open(BASE+'/', timeout=60).read().decode('utf-8','replace')
uuid=re.search(r'upload\.php\?uuid=([a-f0-9]+)', html).group(1)
js=op.open(f'{BASE}/filenow_upload-s3.js.php?uuid={uuid}&iframe=1', timeout=60).read().decode('utf-8','replace')
csrf=re.search(r'csrf_token_check=([a-f0-9]+)', js).group(1)
print('uuid', uuid, 'csrf', csrf, flush=True)

resp=post(f'{BASE}/_server.php?csrf_token_check={csrf}', {
    'action':'getUploadURL',
    'upload_files': json.dumps({'0':{'filename':NAME,'size':SIZE}}),
})
print('getUploadURL ->', resp[:500], flush=True)
data=json.loads(resp)
srv=(data['servers'][0] if isinstance(data['servers'],list) else data['servers']['0'])
method=srv['method']; url=srv['url']; file_key=srv['file_key']
print('method', method, 'file_key', file_key, flush=True)

if method=='put':
    import subprocess
    out=subprocess.run(['curl','-s','-T',FILE,url], capture_output=True, text=True, timeout=3600)
    print('PUT done', out.returncode, out.stdout[:200], out.stderr[:200], flush=True)
else:
    import subprocess
    out=subprocess.run(['curl','-s',
        '-H', f'Referer: {BASE}/upload.php?uuid={uuid}&iframe=1',
        '-H', f'Origin: {BASE}',
        '-F', 'ajax=1', '-F', f'uuid={uuid}', '-F', 'country=US', '-F', 'autolang=ja',
        '-F', f'file_1=@{FILE};filename={NAME}',
        '-F', f'file_1_name={NAME}', '-F', 'file_1_type=', '-F', 'filecnt=1',
        url], capture_output=True, text=True, timeout=3600)
    body=out.stdout.strip()
    print('POST via curl rc', out.returncode, body[:200], out.stderr[:200], flush=True)
    if body.startswith('OK:'):
        print('DOWNLOAD_URL:', body[3:].strip())
        print('HASH:', body[3:].strip().rsplit('/',1)[-1])
        sys.exit(0)
    print('UPLOAD FAILED:', body[:300]); sys.exit(1)

if method!='put':
    print('no registration needed'); sys.exit(1)
resp=post(f'{BASE}/_server.php', {
    'action':'registerFileByUser','csrf_token_check':csrf,'uuid':uuid,
    'file_key':file_key,'thumimg':'',
})
print('register ->', resp[:500], flush=True)
d=json.loads(resp)
print('DOWNLOAD_URL:', d.get('url'))
print('HASH:', d.get('hash'))
