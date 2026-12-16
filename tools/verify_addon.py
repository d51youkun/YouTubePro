#!/usr/bin/env python3
"""Verify YouTubeProAddOn.dylib link attribution.

Regression guard for the 1.9.4 launch crash: the add-on was compiled
locally against hand-written .tbd stubs that wrongly listed
_NSTemporaryDirectory (a Foundation function) as a libSystem export,
so dyld failed at launch with "Symbol not found: _NSTemporaryDirectory
... Expected in: /usr/lib/libSystem.B.dylib".

This checks, from the Mach-O itself:
  * LC_LOAD_DYLIB contains Foundation, UIKit, libSystem and libobjc
  * every undefined symbol is attributed (library ordinal in n_desc)
    to the library that actually provides it:
      _NS...  -> Foundation      _UI... -> UIKit
      _objc_/_class_/_method_/_sel_/_object_/_protocol_ -> libobjc
      anything else -> libSystem (never Foundation/UIKit symbols)
  * _NSTemporaryDirectory / _NSSearchPathForDirectoriesInDomains,
    when referenced, point at Foundation

Used by tools/compile_addon.sh (both the macOS SDK path and the local
stub path), by tools/build_youtubepro.py before packaging, and by the
publish-release workflow on the finished IPA.
"""
import re
import struct
import sys

FOUNDATION = '/System/Library/Frameworks/Foundation.framework/Foundation'
UIKIT = '/System/Library/Frameworks/UIKit.framework/UIKit'
LIBSYSTEM = '/usr/lib/libSystem.B.dylib'
LIBOBJC = '/usr/lib/libobjc.A.dylib'
REQUIRED_LIBS = [FOUNDATION, UIKIT, LIBSYSTEM, LIBOBJC]
FOUNDATION_SYMBOLS = {'_NSTemporaryDirectory',
                      '_NSSearchPathForDirectoriesInDomains'}
OBJC_PREFIXES = ('_objc_', '_class_', '_method_', '_sel_', '_object_',
                 '_protocol_')


def parse_addon(data):
    """Return (load_dylib_paths, {undefined_symbol: library_path})."""
    if len(data) < 32 or struct.unpack_from('<I', data, 0)[0] != 0xfeedfacf:
        raise ValueError('not a 64-bit Mach-O')
    ncmds, = struct.unpack_from('<I', data, 16)
    off = 32
    libs = []
    symtab = None
    for _ in range(ncmds):
        cmd, cmdsize = struct.unpack_from('<II', data, off)
        if cmd in (0xc, 0x80000018, 0x8000001f):  # LOAD_DYLIB / WEAK / REEXPORT
            str_off, = struct.unpack_from('<I', data, off + 8)
            libs.append(data[off + str_off:off + cmdsize]
                        .split(b'\0')[0].decode('utf-8', 'replace'))
        elif cmd == 0x2:  # LC_SYMTAB
            symtab = struct.unpack_from('<IIII', data, off + 8)
        off += cmdsize
    undef = {}
    if symtab:
        symoff, nsyms, stroff, _ = symtab
        for i in range(nsyms):
            n_strx, n_type, _sect, n_desc, _val = struct.unpack_from(
                '<IBBhQ', data, symoff + i * 16)
            if n_type & 0x0e == 0 and n_strx:  # N_UNDF
                name = data[stroff + n_strx:
                            data.index(b'\0', stroff + n_strx)].decode()
                ordinal = (n_desc >> 8) & 0xff
                undef[name] = (libs[ordinal - 1]
                               if 1 <= ordinal <= len(libs)
                               else f'<ordinal {ordinal}>')
    return libs, undef


def expected_library(symbol):
    if symbol in FOUNDATION_SYMBOLS or re.match(r'_NS[A-Z]', symbol):
        return FOUNDATION
    if re.match(r'_UI[A-Z]', symbol):
        return UIKIT
    if symbol.startswith(OBJC_PREFIXES):
        return LIBOBJC
    return LIBSYSTEM


def verify_addon_bytes(data):
    """Return a list of error strings; empty means the link is sane."""
    errors = []
    try:
        libs, undef = parse_addon(data)
    except Exception as e:
        return [f'cannot parse add-on Mach-O: {e}']
    for lib in REQUIRED_LIBS:
        if lib not in libs:
            errors.append(f'missing LC_LOAD_DYLIB for {lib} (have {libs})')
    if not undef:
        errors.append('no undefined symbols found; cannot verify attribution')
    for symbol, lib in sorted(undef.items()):
        want = expected_library(symbol)
        if lib != want:
            errors.append(f'{symbol} attributed to {lib}, expected {want}')
    return errors


def main(argv):
    if len(argv) != 2:
        print('usage: verify_addon.py <YouTubeProAddOn.dylib>',
              file=sys.stderr)
        return 2
    data = open(argv[1], 'rb').read()
    libs, undef = parse_addon(data)
    print('load dylibs:', libs)
    for symbol, lib in sorted(undef.items()):
        print(f'  {symbol} -> {lib}')
    errors = verify_addon_bytes(data)
    if errors:
        for e in errors:
            print('ERROR:', e, file=sys.stderr)
        return 1
    print('add-on link check OK')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
