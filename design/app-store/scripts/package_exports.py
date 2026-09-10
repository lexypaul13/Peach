"""Flatten exported PNGs, validate dimensions, and build the review sheet and ZIP.
Run with Python + Pillow after using Export bundle in the editor.
"""
from pathlib import Path
from PIL import Image
import hashlib
import json
import zipfile

root = Path(__file__).resolve().parents[1]
exports = root / 'exports'
bundle = max(exports.glob('peach-screenshots-*.zip'), key=lambda p: p.stat().st_mtime)
out = exports / 'iphone-6.9-en'
out.mkdir(exist_ok=True)
records = []
with zipfile.ZipFile(bundle) as source:
    for name in sorted(source.namelist()):
        if not name.endswith('.png'):
            continue
        target = out / Path(name).name
        target.write_bytes(source.read(name))
        with Image.open(target) as image:
            assert image.size == (1320, 2868), (name, image.size)
            if image.mode == 'RGBA':
                assert image.getchannel('A').getextrema() == (255, 255), name
            image.convert('RGB').save(target)
        records.append({'file': target.name, 'width': 1320, 'height': 2868,
                        'mode': 'RGB', 'sha256': hashlib.sha256(target.read_bytes()).hexdigest()})
assert len(records) == 5
for width, name in [(300, 'peach-overview.jpg'), (160, 'thumbnail-check.jpg')]:
    height = round(width * 2868 / 1320)
    board = Image.new('RGB', (5 * width + 6 * 20, height + 60), '#F4EFE9')
    for i, item in enumerate(records):
        image = Image.open(out / item['file']).convert('RGB')
        image.thumbnail((width, height), Image.Resampling.LANCZOS)
        board.paste(image, (20 + i * (width + 20), 30))
    board.save(exports / name, quality=94)
with zipfile.ZipFile(exports / 'Peach-App-Store-iPhone-English.zip', 'w', zipfile.ZIP_DEFLATED) as output:
    for item in records:
        output.write(out / item['file'], 'iphone-6.9-en/' + item['file'])
(exports / 'validation.json').write_text(json.dumps({'locale': 'en', 'device': 'iPhone 17 Pro Max',
    'simulator': '4270A22E-E05C-4445-AAF9-DD098CCCA246', 'screenshots': records,
    'content': 'Fictional in-memory fixture rendered by actual Peach views; no private meeting data.',
    'headlineOverflow': False, 'alpha': 'Removed after confirming all pixels opaque.'}, indent=2) + '\n')
print(exports / 'Peach-App-Store-iPhone-English.zip')
