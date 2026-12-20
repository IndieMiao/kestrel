"""Rebuild the bundled UI font (K10a). Needs fontTools (pip install fonttools); not run by check.py.

  python3 tools/font_subset.py --source NotoSansSC[wght].ttf

Source: Noto Sans SC variable font from google/fonts (OFL 1.1), checked by SHA-256. The weight
axis is pinned to WEIGHT, then the font is cut down to ASCII, every GB2312 character and every
non-ASCII character found in game/data/*.json and game/src/**/*.gd. Hinting is dropped (Godot
renders unhinted by default on mobile); layout features are kept. Prints a JSON report.
"""
import argparse, hashlib, json, sys
from pathlib import Path
root = Path(__file__).resolve().parents[1]
SOURCE_URL = 'https://github.com/google/fonts/raw/a85815a42757630ce188fdad368c2dfc444d4773/ofl/notosanssc/NotoSansSC%5Bwght%5D.ttf'
SOURCE_SHA256 = 'a3041811a78c361b1de50f953c805e0244951c21c5bd412f7232ef0d899af0da'
WEIGHT = 500
OUT = root / 'game' / 'assets' / 'fonts' / 'NotoSansSC-Medium.subset.ttf'

def gb2312():
    out = set()
    for hi in range(0xA1, 0xF8):
        for lo in range(0xA1, 0xFF):
            try:
                out.add(bytes([hi, lo]).decode('gb2312'))
            except UnicodeDecodeError:
                pass
    return out

def repo_chars():
    out = set()
    files = sorted((root / 'game' / 'data').glob('*.json')) + sorted((root / 'game' / 'src').rglob('*.gd'))
    for f in files:
        out |= {c for c in f.read_text(encoding='utf-8') if ord(c) > 0x7E}
    return out

def charset():
    chars = {chr(c) for c in range(0x20, 0x7F)} | gb2312() | repo_chars()
    return sorted(c for c in chars if c.isprintable() or c == '　')

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--source', required=True)
    ap.add_argument('--out', default=str(OUT))
    a = ap.parse_args()
    src = Path(a.source).read_bytes()
    if hashlib.sha256(src).hexdigest() != SOURCE_SHA256:
        sys.exit('source SHA-256 mismatch; download ' + SOURCE_URL)
    from fontTools.ttLib import TTFont
    from fontTools.varLib import instancer
    from fontTools import subset
    font = instancer.instantiateVariableFont(TTFont(a.source), {'wght': WEIGHT}, updateFontNames=True)
    chars = charset()
    opts = subset.Options()
    opts.layout_features = ['*']
    opts.hinting = False
    opts.name_IDs = ['*']
    opts.name_languages = ['*']
    opts.notdef_outline = True
    sub = subset.Subsetter(opts)
    sub.populate(unicodes=[ord(c) for c in chars])
    sub.subset(font)
    out = Path(a.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    font.recalcTimestamp = False          # keep head.modified from the source: same bytes every run
    font.save(str(out))
    cmap = TTFont(str(out)).getBestCmap()
    missing = [c for c in chars if ord(c) not in cmap and not c.isspace()]
    print(json.dumps({'out': str(out.relative_to(root)) if out.is_relative_to(root) else str(out),
        'sha256': hashlib.sha256(out.read_bytes()).hexdigest(), 'bytes': out.stat().st_size,
        'weight': WEIGHT, 'requested': len(chars), 'cmap': len(cmap), 'missing_in_source': missing},
        ensure_ascii=False, indent=1))

if __name__ == '__main__':
    main()
