#!/usr/bin/env python3
"""Check the upstream tweak repository for the latest arm64 deb.

Prints JSON and, when GITHUB_OUTPUT is set, writes step outputs.
The upstream identifier lives only in this file / workflow internals.
"""
import json, os, sys, urllib.request

PACKAGES_URL = 'https://repo.ikghd.me/Packages'
PACKAGE = 'me.ikghd.ytkplus'
ARCH = 'iphoneos-arm64'


def main():
    req = urllib.request.Request(PACKAGES_URL, headers={'User-Agent': 'Sileo/2.5'})
    text = urllib.request.urlopen(req, timeout=60).read().decode('utf-8', 'replace')
    best = None
    for stanza in text.split('\n\n'):
        fields = {}
        for line in stanza.splitlines():
            if ': ' in line:
                k, v = line.split(': ', 1)
                fields[k.strip()] = v.strip()
        if fields.get('Package') == PACKAGE and fields.get('Architecture') == ARCH:
            best = fields
    if not best:
        print('upstream package not found', file=sys.stderr)
        sys.exit(1)
    result = {
        'version': best['Version'],
        'filename': best['Filename'].lstrip('./'),
        'sha256': best.get('SHA256', ''),
        'size': best.get('Size', ''),
        'url': 'https://repo.ikghd.me/' + best['Filename'].lstrip('./'),
    }
    print(json.dumps(result))
    out = os.environ.get('GITHUB_OUTPUT')
    if out:
        with open(out, 'a') as f:
            for k, v in result.items():
                f.write(f'{k}={v}\n')


if __name__ == '__main__':
    main()
