#!/usr/bin/env python3
"""Check the upstream repository for the latest release IPA.

Upstream: itzzace/ytkace (MIT, free). Picks the newest release asset that
matches YTKACE_<ver>_YouTube_<ytver>.ipa (the non-iOS16 build).
Prints JSON and, when GITHUB_OUTPUT is set, writes step outputs.
"""
import json, os, re, sys, urllib.request

API = 'https://api.github.com/repos/itzzace/ytkace/releases/latest'


def main():
    req = urllib.request.Request(API, headers={
        'User-Agent': 'YouTubePro-auto-update',
        'Accept': 'application/vnd.github+json',
    })
    token = os.environ.get('GH_TOKEN') or os.environ.get('GITHUB_TOKEN')
    if token:
        req.add_header('Authorization', f'Bearer {token}')
    rel = json.load(urllib.request.urlopen(req, timeout=60))
    tag = rel['tag_name'].lstrip('v')
    best = None
    for asset in rel.get('assets', []):
        m = re.fullmatch(r'YTKACE_([\d.]+)_YouTube_([\d.]+)\.ipa', asset['name'])
        if m:
            best = (asset, m.group(1), m.group(2))
    if not best:
        print('upstream IPA asset not found', file=sys.stderr)
        sys.exit(1)
    asset, version, yt_version = best
    result = {
        'version': version,
        'tag': rel['tag_name'],
        'youtube_version': yt_version,
        'filename': asset['name'],
        'size': str(asset['size']),
        'url': asset['browser_download_url'],
    }
    print(json.dumps(result))
    out = os.environ.get('GITHUB_OUTPUT')
    if out:
        with open(out, 'a') as f:
            for k, v in result.items():
                f.write(f'{k}={v}\n')


if __name__ == '__main__':
    main()
