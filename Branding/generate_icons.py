#!/usr/bin/env python3
"""Rebuild every RomMCast icon from Branding/rommcast-logo-source.png (needs Pillow).

    python3 Branding/generate_icons.py
"""
import base64, io, os
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
os.chdir(ROOT)
src = Image.open('Branding/rommcast-logo-source.png').convert('RGB')

# The source is a rounded tile on black. Cut a square from inside the tile, clear of its corners.
full = src.crop((168, 170, 1082, 1084))           # 914 x 914, all tile, no black

def save(img, path, size, opaque=False):
    out = img.resize((size, size), Image.LANCZOS)
    if opaque:
        out = out.convert('RGB')
    os.makedirs(os.path.dirname(path), exist_ok=True)
    out.save(path)

def rounded(img, size, radius):
    m = Image.new('L', (size, size), 0)
    ImageDraw.Draw(m).rounded_rectangle((0, 0, size - 1, size - 1), radius=radius, fill=255)
    out = img.resize((size, size), Image.LANCZOS).convert('RGBA')
    out.putalpha(m)
    return out

# iOS / iPadOS: full-bleed opaque square; the system rounds it.
save(full, 'Platforms/iOS/AppIcon.xcassets/AppIcon.appiconset/icon-1024.png', 1024, opaque=True)

# In-app mark (the app clips its corners).
for sc in [1, 2, 3]:
    save(full, f'Resources/Assets.xcassets/RomMCastMark.imageset/mark@{sc}x.png', 80 * sc)

# macOS: Apple's grid, an 824 pt rounded tile centered on a transparent 1024 canvas, soft shadow.
canvas = Image.new('RGBA', (1024, 1024), (0, 0, 0, 0))
shadow = Image.new('RGBA', (1024, 1024), (0, 0, 0, 0))
ImageDraw.Draw(shadow).rounded_rectangle((100, 112, 923, 935), radius=185, fill=(0, 0, 0, 110))
canvas.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(14)))
canvas.alpha_composite(rounded(full, 824, 185), (100, 100))
canvas.save('Branding/rommcast-icon-1024.png')
for s in [16, 32, 64, 128, 256, 512, 1024]:
    canvas.resize((s, s), Image.LANCZOS).save(f'Platforms/macOS/AppIcon.xcassets/AppIcon.appiconset/icon_{s}.png')

# tvOS: Back = the tile's own dark gradient, Front = the neon controller lifted off it by brightness.
top, bottom = (27, 34, 58), (12, 13, 29)
def gradient(w, h):
    g = Image.new('RGB', (w, h))
    d = ImageDraw.Draw(g)
    for y in range(h):
        t = y / max(h - 1, 1)
        d.line([(0, y), (w, y)], fill=tuple(round(a + (b - a) * t) for a, b in zip(top, bottom)))
    return g

glyph = full.convert('RGBA')
px = glyph.load()
for y in range(glyph.height):
    for x in range(glyph.width):
        r, g, b, _ = px[x, y]
        a = max(0, min(255, (max(r, g, b) - 62) * 255 // 70))
        px[x, y] = (r, g, b, a)

def tv_front(w, h, frac):
    layer = Image.new('RGBA', (w, h), (0, 0, 0, 0))
    s = int(h * frac)
    layer.alpha_composite(glyph.resize((s, s), Image.LANCZOS), ((w - s) // 2, (h - s) // 2))
    return layer

B = 'Platforms/tvOS/AppIcon.xcassets/App Icon & Top Shelf Image.brandassets'
for name, w, h, scales in [('App Icon', 400, 240, [1, 2]), ('App Icon - App Store', 1280, 768, [1])]:
    for sc in scales:
        gradient(w * sc, h * sc).save(f'{B}/{name}.imagestack/Back.imagestacklayer/Content.imageset/back@{sc}x.png')
        tv_front(w * sc, h * sc, 1.05).save(f'{B}/{name}.imagestack/Front.imagestacklayer/Content.imageset/front@{sc}x.png')
for name, w, h in [('Top Shelf Image', 1920, 720), ('Top Shelf Image Wide', 2320, 720)]:
    for sc in [1, 2]:
        shelf = gradient(w * sc, h * sc).convert('RGBA')
        shelf.alpha_composite(tv_front(w * sc, h * sc, 1.1))
        shelf.convert('RGB').save(f'{B}/{name}.imageset/shelf@{sc}x.png')

# README wordmark: the logo plus the name.
buf = io.BytesIO()
rounded(full, 260, 58).save(buf, 'PNG')
mark64 = base64.b64encode(buf.getvalue()).decode()
open('Branding/rommcast-wordmark.svg', 'w').write(f'''<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" viewBox="0 0 1240 300">
  <image x="0" y="20" width="260" height="260" href="data:image/png;base64,{mark64}"/>
  <defs><linearGradient id="n" x1="0" y1="0" x2="1" y2="0">
    <stop offset="0" stop-color="#4FC3FF"/><stop offset="0.4" stop-color="#B44BFF"/><stop offset="0.75" stop-color="#FF5FA2"/><stop offset="1" stop-color="#FF9A4D"/>
  </linearGradient></defs>
  <text x="300" y="186" font-family="-apple-system, 'SF Pro Display', 'Helvetica Neue', Arial, sans-serif" font-size="150" font-weight="300" letter-spacing="6" fill="#FFFFFF">RomM<tspan fill="url(#n)">Cast</tspan></text>
  <text x="306" y="256" font-family="-apple-system, 'SF Pro Text', 'Helvetica Neue', Arial, sans-serif" font-size="40" font-weight="400" letter-spacing="3" fill="#A99BE8">A client for RomM</text>
</svg>
''')
print('icons rebuilt from rommcast-logo-source.png')
