"""Render Liquid Glass style Lumi icon options with Pillow (2x supersampled)."""
import sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageChops, ImageFont

S = 2048
K = S / 1024
OUT = sys.argv[1]


def hexa(c, a=1.0):
    c = c.lstrip('#')
    return tuple(int(c[i:i + 2], 16) for i in (0, 2, 4)) + (int(a * 255),)


def mask_rr(box, r, grow=0):
    m = Image.new('L', (S, S), 0)
    x0, y0, x1, y1 = box
    ImageDraw.Draw(m).rounded_rectangle(
        [(x0 - grow) * K, (y0 - grow) * K, (x1 + grow) * K, (y1 + grow) * K], radius=(r + grow) * K, fill=255)
    return m


def grad(stops, p0, p1):
    """Linear gradient across the canvas from p0 to p1 (1024 coords), stops [(t, rgba)]."""
    ys, xs = np.mgrid[0:S, 0:S].astype(np.float32) / K
    d = np.array(p1, np.float32) - np.array(p0, np.float32)
    t = ((xs - p0[0]) * d[0] + (ys - p0[1]) * d[1]) / (d @ d)
    t = np.clip(t, 0, 1)
    out = np.zeros((S, S, 4), np.float32)
    ts = [s[0] for s in stops]
    for ch in range(4):
        out[..., ch] = np.interp(t, ts, [s[1][ch] for s in stops])
    return Image.fromarray(out.astype(np.uint8))


def blob(img, center, radius, color, alpha, blur):
    layer = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    cx, cy = center
    ImageDraw.Draw(layer).ellipse([(cx - radius) * K, (cy - radius) * K, (cx + radius) * K, (cy + radius) * K],
                                  fill=hexa(color, alpha))
    return Image.alpha_composite(img, layer.filter(ImageFilter.GaussianBlur(blur * K)))


def clip(img, m):
    out = img.copy()
    out.putalpha(ImageChops.multiply(img.getchannel('A'), m))
    return out


def shadow(box, r, dy, blur, alpha):
    m = mask_rr((box[0], box[1] + dy, box[2], box[3] + dy), r)
    layer = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    layer.putalpha(m.point(lambda v: int(v * alpha)))
    return layer.filter(ImageFilter.GaussianBlur(blur * K))


def rim(box, r, width, top_a, bot_a, color='#FFFFFF'):
    outer, inner = mask_rr(box, r), mask_rr(box, r, grow=-width)
    ring = ImageChops.subtract(outer, inner)
    g = grad([(0, hexa(color, top_a)), (0.5, hexa(color, (top_a + bot_a) / 2 * 0.6)), (1, hexa(color, bot_a))],
             (0, box[1]), (0, box[3]))
    return clip(g, ring)


def sheen(box, r, a, frac=0.5, inset=0):
    b = (box[0] + inset, box[1] + inset, box[2] - inset, box[3] - inset)
    h = b[3] - b[1]
    g = grad([(0, hexa('#FFFFFF', a)), (1, hexa('#FFFFFF', 0))], (0, b[1]), (0, b[1] + h * frac))
    return clip(g, mask_rr(b, max(r - inset, 1)))


def glass_segment(img, box, color2, glow_a=0.55, frosted=None):
    r = (box[3] - box[1]) / 2
    if frosted is not None:
        base = Image.new('RGBA', (S, S), hexa('#FFFFFF', frosted))
    else:
        base = grad([(0, hexa(color2[0])), (1, hexa(color2[1]))], (box[0], 0), (box[2], 0))
        glow = clip(base, mask_rr(box, r, grow=6)).filter(ImageFilter.GaussianBlur(22 * K))
        glow.putalpha(glow.getchannel('A').point(lambda v: int(v * glow_a)))
        img = Image.alpha_composite(img, glow)
    img = Image.alpha_composite(img, clip(base, mask_rr(box, r)))
    img = Image.alpha_composite(img, sheen(box, r, 0.55, frac=0.55, inset=5))
    img = Image.alpha_composite(img, rim(box, r, 2.5, 0.75, 0.15))
    return img


ICON = (100, 100, 924, 924)
ICON_R = 185
CAP = (150, 428, 874, 596)
CAP_R = 84
SEGS = [(190, 466, 442, 558), (458, 466, 578, 558), (594, 466, 714, 558), (730, 466, 834, 558)]


def render(opt, small=False):
    global CAP, CAP_R, SEGS
    if small:  # 16/32px: thicker capsule, three blocks
        CAP, CAP_R = (130, 372, 894, 652), 140
        SEGS = [(180, 422, 470, 602), (490, 422, 670, 602), (690, 422, 844, 602)]
    else:
        CAP, CAP_R = (150, 428, 874, 596), 84
        SEGS = [(190, 466, 442, 558), (458, 466, 578, 558), (594, 466, 714, 558), (730, 466, 834, 558)]
    img = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    img = Image.alpha_composite(img, shadow(ICON, ICON_R, 14, 26, 0.30))
    bg = grad(opt['bg'], *opt['bg_dir'])
    for b in opt['blobs']:
        bg = blob(bg, *b)
    icon_mask = mask_rr(ICON, ICON_R)
    img = Image.alpha_composite(img, clip(bg, icon_mask))
    img = Image.alpha_composite(img, sheen(ICON, ICON_R, opt['icon_sheen'], frac=0.45))
    img = Image.alpha_composite(img, rim(ICON, ICON_R, 3, 0.85, 0.25))

    # glass capsule: frosted copy of what is behind, tinted, with specular rim
    img = Image.alpha_composite(img, clip(shadow(CAP, CAP_R, 20, 26, opt['cap_shadow']), icon_mask))
    cap_mask = mask_rr(CAP, CAP_R)
    frost = img.filter(ImageFilter.GaussianBlur(28 * K))
    frost = Image.alpha_composite(frost, Image.new('RGBA', (S, S), hexa(*opt['cap_tint'])))
    img = Image.alpha_composite(img, clip(frost, cap_mask))
    img = Image.alpha_composite(img, sheen(CAP, CAP_R, 0.45, frac=0.5, inset=6))
    img = Image.alpha_composite(img, rim(CAP, CAP_R, 3.5, 0.95, 0.35))

    for box, seg in zip(SEGS, opt['segs']):
        if isinstance(seg, float):
            img = glass_segment(img, box, None, frosted=seg)
        else:
            img = glass_segment(img, box, seg)
    return img.resize((1024, 1024), Image.LANCZOS)


OPTIONS = {
    'A': dict(  # 晨雾: light frosted
        bg=[(0, hexa('#F5F9FF')), (1, hexa('#C8DDF7'))], bg_dir=((0, 100), (0, 924)),
        blobs=[((250, 230), 230, '#9CC4FF', 0.75, 90), ((800, 820), 260, '#7FE6F2', 0.8, 100),
               ((820, 220), 170, '#D8CCFF', 0.6, 80)],
        icon_sheen=0.55, cap_tint=('#FFFFFF', 0.30), cap_shadow=0.20,
        segs=[('#3D8BFF', '#1E6FD9'), ('#2FD8EA', '#19C2D6'), 0.55, 0.55]),
    'B': dict(  # 海蓝: vivid brand gradient
        bg=[(0, hexa('#2F86FF')), (0.55, hexa('#1E6FD9')), (1, hexa('#19C2D6'))], bg_dir=((100, 100), (924, 924)),
        blobs=[((300, 220), 220, '#7DB9FF', 0.8, 90), ((820, 800), 240, '#3FE6D6', 0.85, 100),
               ((180, 860), 200, '#6B5CFF', 0.45, 100)],
        icon_sheen=0.40, cap_tint=('#FFFFFF', 0.22), cap_shadow=0.28,
        segs=[('#FFFFFF', '#D6E9FF'), ('#B8FAFF', '#7DF0FF'), 0.30, 0.30]),
    'C': dict(  # 极光: multicolor marquee echo
        bg=[(0, hexa('#4C5BF0')), (0.5, hexa('#2A7DE8')), (1, hexa('#19B9D6'))], bg_dir=((100, 100), (924, 924)),
        blobs=[((220, 250), 230, '#8B6CFF', 0.7, 100), ((840, 260), 180, '#FF9F6B', 0.45, 90),
               ((780, 840), 250, '#3FE0C0', 0.75, 100)],
        icon_sheen=0.40, cap_tint=('#FFFFFF', 0.20), cap_shadow=0.28,
        segs=[('#2F86FF', '#19C2D6'), ('#3FE0A0', '#2BD3C8'), ('#FFB15C', '#FF8A3D'), 0.32]),
}

NAMES = {'A': 'A · 晨雾（浅色磨砂）', 'B': 'B · 海蓝（品牌蓝青渐变）', 'C': 'C · 极光（多彩，呼应跑马灯）'}

if len(sys.argv) > 2:  # export one option as AppIcon.appiconset PNGs
    key, dest = sys.argv[2], sys.argv[3]
    big, small = render(OPTIONS[key]), render(OPTIONS[key], small=True)
    big.save(f'{OUT}/lumi-glass-{key}.png'); small.save(f'{OUT}/lumi-glass-{key}-small.png')
    for name, px in [('16x16', 16), ('16x16@2x', 32), ('32x32', 32), ('32x32@2x', 64), ('128x128', 128),
                     ('128x128@2x', 256), ('256x256', 256), ('256x256@2x', 512), ('512x512', 512), ('512x512@2x', 1024)]:
        src = small if px <= 32 else big
        src.resize((px, px), Image.LANCZOS).save(f'{dest}/icon_{name}.png')
    sys.exit(0)

icons = {}
for key, opt in OPTIONS.items():
    icons[key] = render(opt)
    icons[key].save(f'{OUT}/lumi-glass-{key}.png')

# preview sheet: each option large + small sizes on light and dark backgrounds
font = ImageFont.truetype('/System/Library/Fonts/Hiragino Sans GB.ttc', 30)
W, H = 1500, 760
sheet = Image.new('RGBA', (W, H), hexa('#F2F2F5'))
d = ImageDraw.Draw(sheet)
d.rectangle([0, 520, W, H], fill=hexa('#1E1E22'))
for i, key in enumerate('ABC'):
    x = 40 + i * 490
    big = icons[key].resize((400, 400), Image.LANCZOS)
    sheet.alpha_composite(big, (x + 10, 70))
    d.text((x + 20, 18), NAMES[key], font=font, fill=hexa('#222222'))
    sx = x + 40
    for size in (128, 64, 32, 16):
        sm = icons[key].resize((size, size), Image.LANCZOS)
        sheet.alpha_composite(sm, (sx, 640 - size // 2))
        sx += size + 30
sheet.save(f'{OUT}/lumi-glass-preview.png')
print('ok')
