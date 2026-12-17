#!/usr/bin/env python3
"""Gera todas as texturas PNG do jogo (arte 100% original/procedural).

Saída em game/assets/textures/. Requer Pillow e numpy.
Uso: python3 tools/gen_art.py [--characters-only]
"""
from __future__ import annotations

import colorsys
import math
import random
import shutil
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont, PngImagePlugin

sys.path.insert(0, str(Path(__file__).resolve().parent))
import roster  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "game" / "assets" / "textures"
FONT_DIR = ROOT / "game" / "assets" / "fonts"
INTER = Path("/usr/share/fonts/opentype/inter/Inter-ExtraBold.otf")
CJK = Path("/usr/share/fonts/opentype/noto/NotoSansCJK-Bold.ttc")
RARITY_COLORS = {"raro": "#2F80ED", "epico": "#9B51E0", "lendario": "#F2C94C", "mitico": "#EB5757", "world_class": "#FFFFFF"}
rng = random.Random(7)
nrng = np.random.default_rng(7)


def hexc(h: str, a: int = 255):
    h = h.lstrip("#")
    return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16), a)


def mix(c1, c2, t):
    return tuple(int(c1[i] + (c2[i] - c1[i]) * t) for i in range(4))


def save(img: Image.Image, rel: str) -> None:
    p = OUT / rel
    p.parent.mkdir(parents=True, exist_ok=True)
    if rel.startswith(("portraits/", "faces/")):
        info = PngImagePlugin.PngInfo()
        info.add_text("Software", "CodeRabbit procedural character artwork")
        img.save(p, optimize=True, pnginfo=info)
    else:
        img.save(p, optimize=True)


def font(path: Path, size: int, index: int = 0):
    return ImageFont.truetype(str(path), size, index=index)


# ------------------------------------------------------------------ campo e bola
def tileable_noise(size: int, octaves: int = 5) -> np.ndarray:
    total = np.zeros((size, size))
    amp, norm = 1.0, 0.0
    for o in range(octaves):
        n = 2 ** (o + 2)
        small = nrng.random((n, n))
        img = Image.fromarray((small * 255).astype(np.uint8)).resize((size, size), Image.BICUBIC)
        total += np.asarray(img, dtype=float) / 255.0 * amp
        norm += amp
        amp *= 0.55
    return total / norm


def gen_field() -> None:
    size = 512
    n = tileable_noise(size)
    blades = nrng.random((size, size)) * 0.5
    v = np.clip(0.62 + (n - 0.5) * 0.55 + (blades - 0.25) * 0.18, 0, 1)
    rgb = np.stack([v * 0.82, v * 1.0, v * 0.78], axis=-1)
    save(Image.fromarray((np.clip(rgb, 0, 1) * 255).astype(np.uint8)).convert("RGBA"), "field/grass.png")

    # Concreto/arquibancada escura para o entorno
    c = np.clip(0.28 + (tileable_noise(256, 4) - 0.5) * 0.25, 0, 1)
    save(Image.fromarray((np.stack([c * 0.8, c * 0.85, c, np.ones_like(c)], -1) * 255).astype(np.uint8), "RGBA"), "field/concrete.png")

    # Bola: campo equirretangular com "gomos" escuros
    w, h = 512, 256
    img = Image.new("RGBA", (w, h), (246, 246, 246, 255))
    d = ImageDraw.Draw(img)
    pts = [(0.12, 0.5), (0.37, 0.5), (0.62, 0.5), (0.87, 0.5), (0.25, 0.15), (0.75, 0.15), (0.25, 0.85), (0.75, 0.85), (0.5, 0.1), (0.5, 0.9)]
    for ux, vy in pts:
        cx, cy, r = ux * w, vy * h, 26
        poly = [(cx + r * math.cos(math.radians(a)), cy + r * math.sin(math.radians(a))) for a in range(-90, 270, 72)]
        d.polygon(poly, fill=(22, 26, 40, 255))
        for (px, py) in poly:
            d.line([(px, py), (cx + (px - cx) * 1.9, cy + (py - cy) * 1.9)], fill=(70, 74, 90, 255), width=3)
    save(img.filter(ImageFilter.GaussianBlur(0.8)), "field/ball.png")


# ------------------------------------------------------------------ uniformes
def gen_kits() -> None:
    for kid, k in roster.KITS.items():
        main, sec = hexc(k["main"]), hexc(k["sec"])
        img = Image.new("RGBA", (128, 128), main)
        d = ImageDraw.Draw(img)
        pat = k["pattern"]
        if pat == "stripes":
            for x in range(0, 128, 32):
                d.rectangle([x + 10, 0, x + 21, 128], fill=sec)
        elif pat == "hoops":
            for y in range(0, 128, 32):
                d.rectangle([0, y + 10, 128, y + 21], fill=sec)
        elif pat == "sash":
            d.polygon([(0, 30), (128, 78), (128, 108), (0, 60)], fill=sec)
        d.rectangle([0, 0, 128, 10], fill=sec)
        arr = np.asarray(img, dtype=float) / 255.0
        shade = 0.92 + 0.08 * tileable_noise(128, 3)[..., None]
        arr[..., :3] = np.clip(arr[..., :3] * shade, 0, 1)
        save(Image.fromarray((arr * 255).astype(np.uint8), "RGBA"), f"kits/kit_{kid}.png")


# --------------------------------------------------------------------- rostos
def draw_face(d: ImageDraw.ImageDraw, w: int, h: int, c: dict) -> None:
    """Rosto transparente para o modelo 3D, com olhar e cor da ficha."""
    ink = (12, 17, 28, 255)
    hair = hexc(c["hc"])
    eye_w, eye_h = w * 0.22, h * 0.28
    for side, col in ((-1, hexc(c["eyes"])), (1, hexc(c.get("eyes2") or c["eyes"]))):
        cx, cy = w * 0.5 + side * w * 0.22, h * 0.56
        d.polygon([(cx - eye_w * 0.5, cy - eye_h * 0.40 + side * 2),
                   (cx + eye_w * 0.5, cy - eye_h * 0.40 - side * 2),
                   (cx + eye_w * 0.38, cy + eye_h * 0.43),
                   (cx - eye_w * 0.38, cy + eye_h * 0.43)], fill=(247, 250, 252, 255))
        d.ellipse((cx - eye_w * 0.16, cy - eye_h * 0.42, cx + eye_w * 0.16, cy + eye_h * 0.42), fill=col)
        d.ellipse((cx - eye_w * 0.065, cy - eye_h * 0.28, cx + eye_w * 0.065, cy + eye_h * 0.30), fill=ink)
        d.ellipse((cx - eye_w * 0.11, cy - eye_h * 0.32, cx - eye_w * 0.02, cy - eye_h * 0.16), fill=(255, 255, 255, 255))
        d.line([(cx - eye_w * 0.53, cy - eye_h * 0.42 + side * 2),
                (cx + eye_w * 0.53, cy - eye_h * 0.42 - side * 2)], fill=ink, width=max(2, w // 70))
        d.line([(cx - eye_w * 0.50, cy - eye_h * 0.9 + side * 4),
                (cx + eye_w * 0.45, cy - eye_h * 0.9 - side * 4)], fill=hair, width=max(2, w // 70))
    d.line([(w * 0.47, h * 0.87), (w * 0.53, h * 0.87)], fill=(106, 52, 59, 255), width=max(2, w // 80))
    if c.get("glasses"):
        for side in (-1, 1):
            cx = w * 0.5 + side * w * 0.22
            d.rounded_rectangle((cx - eye_w * 0.62, h * 0.39, cx + eye_w * 0.62, h * 0.74),
                                radius=w * 0.015, outline=ink, width=max(2, w // 65))
        d.line([(w * 0.43, h * 0.52), (w * 0.57, h * 0.52)], fill=ink, width=max(2, w // 80))

def gen_faces(chars: list[dict]) -> None:
    for c in chars:
        img = Image.new("RGBA", (512, 256), (0, 0, 0, 0))
        draw_face(ImageDraw.Draw(img), 512, 256, c)
        save(img.resize((256, 128), Image.Resampling.LANCZOS), f"faces/face_{c['id']}.png")


# -------------------------------------------------------------------- retratos
def draw_hair(d: ImageDraw.ImageDraw, style: str, col, acc, cx: float, cy: float, r: float) -> None:
    def cap(extra=0.0):
        d.ellipse([cx - r * 1.08, cy - r * 1.18 - extra, cx + r * 1.08, cy + r * 0.25], fill=col)
    if style == "bald":
        d.ellipse([cx - r * 0.4, cy - r * 0.95, cx - r * 0.1, cy - r * 0.7], fill=(255, 255, 255, 90))
        return
    if style in ("short", "bob", "long", "ponytail"):
        cap()
        d.polygon([(cx - r * 1.05, cy - r * 0.1), (cx - r * 0.3, cy - r * 0.55), (cx + r * 0.25, cy - r * 0.2), (cx + r * 1.05, cy - r * 0.55),
                   (cx + r * 1.08, cy - r * 0.1), (cx, cy - r * 0.78)], fill=col)
    if style == "bob":
        d.polygon([(cx - r * 1.1, cy - r * 0.4), (cx - r * 1.2, cy + r * 0.75), (cx - r * 0.75, cy + r * 0.7), (cx - r * 0.8, cy - r * 0.3)], fill=col)
        d.polygon([(cx + r * 1.1, cy - r * 0.4), (cx + r * 1.2, cy + r * 0.75), (cx + r * 0.75, cy + r * 0.7), (cx + r * 0.8, cy - r * 0.3)], fill=col)
    if style == "long":
        d.polygon([(cx - r * 1.1, cy - r * 0.4), (cx - r * 1.3, cy + r * 2.0), (cx - r * 0.7, cy + r * 1.7), (cx - r * 0.8, cy - r * 0.3)], fill=col)
        d.polygon([(cx + r * 1.1, cy - r * 0.4), (cx + r * 1.3, cy + r * 2.0), (cx + r * 0.7, cy + r * 1.7), (cx + r * 0.8, cy - r * 0.3)], fill=col)
    if style == "ponytail":
        d.polygon([(cx + r * 0.9, cy - r * 0.7), (cx + r * 1.9, cy - r * 0.2), (cx + r * 1.7, cy + r * 1.6), (cx + r * 1.2, cy + r * 0.2)], fill=col)
    if style in ("spiky", "wild"):
        n = 9 if style == "wild" else 7
        for i in range(n):
            a = math.radians(200 + i * (140 / (n - 1)))
            tipr = r * (1.75 if style == "wild" else 1.5) * (0.85 + 0.3 * ((i * 37) % 10) / 10)
            bx1, by1 = cx + r * 0.95 * math.cos(a - 0.2), cy + r * 0.95 * math.sin(a - 0.2)
            bx2, by2 = cx + r * 0.95 * math.cos(a + 0.2), cy + r * 0.95 * math.sin(a + 0.2)
            d.polygon([(bx1, by1), (cx + tipr * math.cos(a), cy + tipr * math.sin(a)), (bx2, by2)], fill=col)
        d.ellipse([cx - r * 1.02, cy - r * 1.05, cx + r * 1.02, cy + r * 0.2], fill=col)
    if style == "pompadour":
        d.ellipse([cx - r * 1.08, cy - r * 1.18, cx + r * 1.08, cy + r * 0.25], fill=col)
        d.polygon([(cx - r * 0.9, cy - r * 0.9), (cx - r * 0.5, cy - r * 1.9), (cx + r * 0.8, cy - r * 1.7), (cx + r * 1.05, cy - r * 0.6)], fill=col)
    if acc:
        a = hexc(acc)
        for off in (-0.45, 0.0, 0.45):
            d.line([(cx + off * r, cy - r * 1.05), (cx + off * r * 1.15, cy - r * 0.3)], fill=a, width=max(3, int(r * 0.09)))


def gradient(w: int, h: int, top, bottom) -> Image.Image:
    arr = np.zeros((h, w, 4), dtype=np.uint8)
    for y in range(h):
        arr[y, :, :] = mix(top, bottom, y / (h - 1))
    return Image.fromarray(arr, "RGBA")


def gen_portraits(chars: list[dict]) -> None:
    """Retratos vetoriais originais: contraste forte e silhuetas individuais."""
    W, H, S = 256, 320, 2
    font_path = FONT_DIR / "Inter-ExtraBold.otf"
    if not font_path.exists():
        font_path = INTER
    for c in chars:
        aura = hexc(c["aura"])
        rarity = hexc(RARITY_COLORS[c["rarity"]])
        img = gradient(W * S, H * S, (9, 18, 36, 255), (3, 8, 19, 255))
        glow = Image.new("RGBA", img.size, (0, 0, 0, 0))
        gd = ImageDraw.Draw(glow)
        gd.ellipse((12 * S, 25 * S, 244 * S, 260 * S), fill=(*aura[:3], 105))
        img.alpha_composite(glow.filter(ImageFilter.GaussianBlur(36 * S)))
        overlay = Image.new("RGBA", img.size, (0, 0, 0, 0))
        od = ImageDraw.Draw(overlay)
        for i in range(-220, 300, 32):
            od.polygon([(i * S, 320 * S), ((i + 5) * S, 320 * S), ((i + 165) * S, 0), ((i + 160) * S, 0)], fill=(*aura[:3], 17))
        od.ellipse((27 * S, 34 * S, 229 * S, 236 * S), outline=(*rarity[:3], 90), width=2 * S)
        od.ellipse((20 * S, 27 * S, 236 * S, 243 * S), outline=(*aura[:3], 48), width=S)
        img.alpha_composite(overlay)
        d = ImageDraw.Draw(img)

        def poly(points, fill):
            d.polygon([(int(x * S), int(y * S)) for x, y in points], fill=fill)

        def line(points, fill, width=1):
            d.line([(int(x * S), int(y * S)) for x, y in points], fill=fill, width=width * S, joint="curve")

        def oval(box, fill, outline=None, width=1):
            d.ellipse(tuple(int(x * S) for x in box), fill=fill, outline=outline, width=width * S)

        skin, hair = hexc(c["skin"]), hexc(c["hc"])
        skin_shadow = mix(skin, (73, 46, 67, 255), 0.25)
        skin_light = mix(skin, (255, 244, 232, 255), 0.16)
        hair_light = mix(hair, (142, 166, 191, 255), 0.28)
        main, sec = hexc(c["kit"]["main"]), hexc(c["kit"]["sec"])
        jersey_shadow = mix(main, (4, 12, 25, 255), 0.50)
        jersey_light = mix(main, (190, 223, 255, 255), 0.23)
        ink = (8, 14, 25, 255)
        style = c["hair"]

        # Silhueta e uniforme; luz lateral reforça a leitura das formas.
        poly([(8, 320), (23, 260), (52, 236), (92, 223), (164, 223), (204, 236), (233, 260), (248, 320)], jersey_shadow)
        poly([(25, 320), (34, 260), (65, 242), (101, 232), (155, 232), (191, 242), (222, 260), (231, 320)], main)
        poly([(25, 320), (34, 260), (65, 242), (91, 237), (78, 320)], jersey_light)
        poly([(176, 238), (191, 242), (222, 260), (231, 320), (193, 320)], jersey_shadow)
        line([(35, 260), (63, 245), (83, 241)], sec, 3)
        line([(221, 260), (193, 245), (173, 241)], sec, 3)
        poly([(105, 187), (151, 187), (151, 228), (164, 236), (128, 258), (92, 236), (105, 228)], skin_shadow)
        poly([(110, 190), (147, 190), (147, 225), (128, 239), (110, 225)], skin)
        poly([(88, 228), (103, 223), (128, 243), (153, 223), (168, 228), (128, 261)], sec)
        poly([(97, 228), (106, 226), (128, 243), (150, 226), (159, 228), (128, 252)], jersey_shadow)

        # Cabelo comprido fica atrás da face e não esconde as feições.
        if style in ("long", "bob", "ponytail"):
            bottom = 244 if style == "long" else 208
            poly([(76, 86), (87, 58), (169, 58), (181, 86), (188, bottom), (164, bottom - 8), (153, 142), (99, 142), (90, bottom - 8), (68, bottom)], hair)
            if style == "ponytail":
                poly([(167, 82), (194, 106), (207, 179), (192, 218), (179, 159)], hair_light)
        # Orelhas e rosto com mandíbula angular.
        oval((75, 123, 94, 158), skin_shadow)
        oval((162, 123, 181, 158), skin_shadow)
        poly([(84, 99), (89, 75), (106, 65), (150, 65), (167, 75), (172, 99), (169, 159), (158, 188), (128, 211), (98, 188), (87, 159)], skin)
        poly([(128, 68), (150, 65), (167, 75), (172, 99), (169, 159), (158, 188), (128, 211), (139, 179), (143, 112)], skin_shadow)
        poly([(90, 101), (96, 79), (111, 72), (105, 156), (99, 180), (91, 153)], skin_light)
        line([(94, 159), (101, 184), (128, 204), (155, 184)], skin_shadow, 2)
        # Olhar estreito e assimétrico, com cor própria de cada personagem.
        for side, eye_color in ((-1, hexc(c["eyes"])), (1, hexc(c.get("eyes2") or c["eyes"]))):
            cx = 128 + side * 21
            poly([(cx - 14, 137 + side * 2), (cx + 12, 137 - side * 2), (cx + 10, 151), (cx - 9, 153)], (246, 249, 251, 255))
            oval((cx - 5, 136, cx + 5, 153), eye_color)
            oval((cx - 2, 139, cx + 2, 151), ink)
            oval((cx - 3, 138, cx, 141), (255, 255, 255, 255))
            line([(cx - 15, 136 + side * 2), (cx + 12, 136 - side * 2)], ink, 3)
            line([(cx - 14, 126 + side * 3), (cx + 12, 125 - side * 3)], hair, 3)
        line([(128, 145), (125, 165), (131, 167)], skin_shadow, 2)
        line([(119, 181), (136, 181)], (93, 48, 58, 255), 2)
        if c.get("glasses"):
            for cx in (107, 149):
                d.rounded_rectangle(((cx - 16) * S, 130 * S, (cx + 16) * S, 158 * S), radius=4 * S, outline=ink, width=3 * S)
            line([(123, 139), (133, 139)], ink, 2)

        # Franja com recortes; cada família conserva sua silhueta e cor da ficha.
        if style != "bald":
            top = 43 if style in ("wild", "spiky", "pompadour") else 56
            poly([(78, 111), (79, 82), (92, 60), (112, top), (151, top + 3), (170, 60), (178, 84), (177, 113), (161, 102), (151, 117), (137, 100), (119, 123), (106, 104), (91, 120)], hair)
            if style in ("wild", "spiky"):
                poly([(80, 92), (66, 68), (91, 73), (87, 45), (110, 60), (118, 28), (131, 56), (151, 30), (157, 59), (181, 46), (171, 78), (189, 75), (175, 105)], hair)
                poly([(84, 101), (102, 77), (112, 102), (128, 82), (137, 106), (153, 81), (171, 104), (160, 111), (151, 99), (137, 117), (121, 100), (106, 121), (96, 105)], hair)
            elif style == "pompadour":
                poly([(85, 84), (89, 47), (111, 30), (160, 37), (177, 68), (165, 92), (139, 77), (111, 91)], hair)
            line([(92, 82), (105, 67), (119, 61)], hair_light, 2)
            line([(141, 60), (158, 68), (168, 81)], hair_light, 2)
            if c.get("hc2"):
                accent = hexc(c["hc2"])
                line([(100, 86), (108, 74), (116, 70)], accent, 4)
                line([(147, 71), (158, 79), (164, 89)], accent, 3)
        else:
            line([(103, 77), (116, 71), (131, 69)], skin_light, 3)

        # Moldura tipográfica de escala legível na grade.
        d.rectangle((24 * S, 13 * S, 56 * S, 16 * S), fill=rarity)
        number_font = font(font_path, 21 * S)
        d.text((224 * S, 15 * S), "%02d" % int(c["num"]), font=number_font, fill=(235, 247, 255, 220), anchor="ra")
        d.rectangle((24 * S, 303 * S, 64 * S, 307 * S), fill=rarity)
        save(img.resize((W, H), Image.Resampling.LANCZOS), f"portraits/{c['id']}.png")

# ---------------------------------------------------------------- molduras
def gen_frames() -> None:
    W, H = 256, 340
    for rid, col in RARITY_COLORS.items():
        img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        d = ImageDraw.Draw(img)
        c = hexc(col)
        if rid == "world_class":
            for t in range(10):
                for side in range(4):
                    pass
            border = Image.new("RGBA", (W, H), (0, 0, 0, 0))
            for y in range(H):
                for x in range(0, W, 1):
                    pass
            hue = np.zeros((H, W, 4), dtype=np.uint8)
            for y in range(H):
                for x in range(W):
                    r, g, b = colorsys.hsv_to_rgb(((x + y) / (W + H)) % 1.0, 0.35, 1.0)
                    hue[y, x] = (int(r * 255), int(g * 255), int(b * 255), 255)
            grad = Image.fromarray(hue, "RGBA")
            mask = Image.new("L", (W, H), 0)
            md = ImageDraw.Draw(mask)
            md.rounded_rectangle([0, 0, W - 1, H - 1], radius=22, fill=255)
            md.rounded_rectangle([10, 10, W - 11, H - 11], radius=14, fill=0)
            img.paste(grad, (0, 0), mask)
            d = ImageDraw.Draw(img)
            for sx, sy in ((30, 28), (W - 36, 60), (40, H - 50), (W - 44, H - 34)):
                d.polygon([(sx, sy - 9), (sx + 3, sy - 3), (sx + 9, sy), (sx + 3, sy + 3), (sx, sy + 9), (sx - 3, sy + 3), (sx - 9, sy), (sx - 3, sy - 3)], fill=(255, 255, 255, 240))
        else:
            d.rounded_rectangle([0, 0, W - 1, H - 1], radius=22, outline=c, width=10)
            d.rounded_rectangle([10, 10, W - 11, H - 11], radius=14, outline=mix(c, (255, 255, 255, 255), 0.5), width=2)
        # faixa inferior para o nome
        band = Image.new("RGBA", (W, 64), (0, 0, 0, 0))
        ImageDraw.Draw(band).rectangle([0, 0, W, 64], fill=(8, 10, 20, 205))
        img.alpha_composite(band, (0, H - 74))
        save(img, f"cards/frame_{rid}.png")


# ------------------------------------------------------------------- ícones
def gen_icons() -> None:
    cols = {"shot": "#FF9F43", "pass": "#4DA3FF", "dash": "#6BE675", "evade": "#B79CFF", "steal": "#FF5C7A", "shockwave": "#FFD166",
            "buff": "#F2C94C", "zone": "#5CC8FF", "block": "#9AA7C0", "vision": "#2AE0C9", "mark": "#EB5757", "rest": "#7CFFB0",
            "copy": "#C792EA", "dribble": "#7DF9FF", "dashshot": "#FF7A3D", "multishot": "#FFB347"}
    for name, col in cols.items():
        S = 128
        img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
        d = ImageDraw.Draw(img)
        c = hexc(col)
        d.ellipse([4, 4, S - 4, S - 4], fill=(12, 16, 30, 235), outline=c, width=6)
        w = (255, 255, 255, 255)
        m = S / 2
        if name in ("shot", "dashshot", "multishot"):
            d.ellipse([34, 54, 62, 82], fill=w)
            d.polygon([(64, 58), (96, 68), (64, 78)], fill=c)
            if name == "multishot":
                d.ellipse([24, 40, 38, 54], fill=c); d.ellipse([24, 84, 38, 98], fill=c)
            if name == "dashshot":
                d.line([(18, 50), (40, 50)], fill=c, width=6); d.line([(14, 76), (34, 76)], fill=c, width=6)
        elif name == "pass":
            d.ellipse([22, 74, 44, 96], fill=w); d.ellipse([84, 32, 106, 54], fill=c)
            d.line([(40, 78), (86, 52)], fill=w, width=6)
        elif name == "dash":
            for i in range(3):
                d.polygon([(26 + i * 24, 40), (50 + i * 24, 64), (26 + i * 24, 88), (36 + i * 24, 64)], fill=c if i else w)
        elif name == "evade":
            d.arc([26, 26, 102, 102], 200, 20, fill=w, width=8)
            d.polygon([(92, 40), (106, 62), (80, 58)], fill=c)
        elif name == "steal":
            d.ellipse([34, 34, 94, 94], outline=w, width=7); d.ellipse([54, 54, 74, 74], fill=c)
        elif name == "shockwave":
            for r in (14, 28, 42):
                d.ellipse([m - r, m - r, m + r, m + r], outline=c if r > 14 else w, width=6)
        elif name == "buff":
            d.polygon([(m, 22), (78, 62), (92, 62), (m, 108), (36, 62), (50, 62)], fill=c)
            d.polygon([(m, 34), (72, 62), (56, 62)], fill=w)
        elif name == "zone":
            for a in range(0, 360, 40):
                d.arc([22, 22, 106, 106], a, a + 22, fill=w, width=8)
            d.ellipse([54, 54, 74, 74], fill=c)
        elif name == "block":
            d.polygon([(m, 20), (96, 36), (92, 74), (m, 108), (36, 74), (32, 36)], fill=w, outline=c)
            d.polygon([(m, 34), (82, 44), (80, 70), (m, 94), (48, 70), (46, 44)], fill=c)
        elif name == "vision":
            d.ellipse([20, 40, 108, 88], outline=w, width=7); d.ellipse([48, 48, 80, 80], fill=c); d.ellipse([58, 58, 70, 70], fill=(10, 10, 20, 255))
        elif name == "mark":
            d.ellipse([30, 30, 98, 98], outline=w, width=6)
            d.line([(m, 14), (m, 114)], fill=c, width=6); d.line([(14, m), (114, m)], fill=c, width=6)
        elif name == "rest":
            d.rectangle([54, 28, 74, 100], fill=w); d.rectangle([28, 54, 100, 74], fill=c)
        elif name == "dribble":
            pts = [(30, 98), (48, 40), (70, 90), (94, 32)]
            d.line(pts, fill=w, width=8, joint="curve")
            d.polygon([(94, 22), (108, 46), (82, 44)], fill=c)
            d.ellipse([22, 94, 40, 112], fill=c)
        elif name == "copy":
            d.rectangle([28, 28, 80, 80], outline=w, width=6); d.rectangle([48, 48, 100, 100], fill=c, outline=w, width=4)
        save(img, f"icons/skill_{name}.png")


# ----------------------------------------------------------------------- UI
def gen_ui() -> None:
    # Fundo do menu: estádio noturno com feixes de luz
    W, H = 1280, 720
    img = gradient(W, H, (10, 16, 44, 255), (4, 6, 18, 255))
    ov = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    od = ImageDraw.Draw(ov)
    for x, a in ((180, 70), (520, 60), (860, 60), (1120, 70)):
        od.polygon([(x - 10, 0), (x + 10, 0), (x + 220, H), (x - 220, H)], fill=(180, 210, 255, a // 4))
    img.alpha_composite(ov.filter(ImageFilter.GaussianBlur(14)))
    d = ImageDraw.Draw(img, "RGBA")
    d.rectangle([0, int(H * 0.72), W, H], fill=(14, 70, 32, 255))
    for i in range(0, W, 120):
        d.polygon([(i, int(H * 0.72)), (i + 60, int(H * 0.72)), (i + 160, H), (i + 40, H)], fill=(18, 88, 40, 255))
    d.line([(0, int(H * 0.72)), (W, int(H * 0.72))], fill=(255, 255, 255, 70), width=3)
    for _ in range(260):
        x, y = rng.randint(0, W), rng.randint(0, int(H * 0.5))
        s = rng.choice((1, 1, 2))
        d.ellipse([x, y, x + s, y + s], fill=(255, 255, 255, rng.randint(60, 200)))
    ball = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(ball).ellipse([1020, 520, 1180, 680], fill=(245, 245, 250, 255))
    img.alpha_composite(ball.filter(ImageFilter.GaussianBlur(1.2)))
    save(img, "ui/menu_bg.png")

    # Logo
    lw, lh = 1100, 260
    logo = Image.new("RGBA", (lw, lh), (0, 0, 0, 0))
    ld = ImageDraw.Draw(logo)
    size1 = 150
    f1 = font(INTER, size1)
    while f1.getlength("STRIKE SOCCER") > lw - 70:  # ajusta o corpo do texto para caber na imagem
        size1 -= 4
        f1 = font(INTER, size1)
    f2 = font(INTER, 82)
    for off, col in (((7, 8), (0, 0, 0, 200)),):
        ld.text((lw // 2 + off[0], 82 + off[1]), "STRIKE SOCCER", font=f1, fill=col, anchor="mm", stroke_width=10, stroke_fill=col)
    ld.text((lw // 2, 82), "STRIKE SOCCER", font=f1, fill=(255, 255, 255, 255), anchor="mm", stroke_width=10, stroke_fill=(20, 30, 80, 255))
    save(logo, "ui/logo.png")

    # Meio-tom (halftone) para as cenas de skill
    S = 256
    ht = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    hd = ImageDraw.Draw(ht)
    for gy in range(0, S, 16):
        for gx in range(0, S, 16):
            off = 8 if (gy // 16) % 2 else 0
            r = 2 + 5 * (gy / S)
            hd.ellipse([gx + off - r, gy - r, gx + off + r, gy + r], fill=(0, 0, 0, 255))
    save(ht, "ui/halftone.png")

    # Vinheta e brilho suave
    v = np.zeros((256, 256, 4), dtype=np.uint8)
    yy, xx = np.mgrid[0:256, 0:256]
    dist = np.sqrt((xx - 128) ** 2 + (yy - 128) ** 2) / 181.0
    v[..., 3] = np.clip((dist - 0.45) * 1.9, 0, 1) * 235
    save(Image.fromarray(v, "RGBA"), "ui/vignette.png")


# ----------------------------------------------------------------------- VFX
def gen_vfx() -> None:
    def radial(size: int, power: float, color=(255, 255, 255)) -> Image.Image:
        yy, xx = np.mgrid[0:size, 0:size]
        dist = np.sqrt((xx - size / 2) ** 2 + (yy - size / 2) ** 2) / (size / 2)
        a = np.clip(1 - dist, 0, 1) ** power
        arr = np.zeros((size, size, 4), dtype=np.uint8)
        arr[..., 0], arr[..., 1], arr[..., 2] = color
        arr[..., 3] = (a * 255).astype(np.uint8)
        return Image.fromarray(arr, "RGBA")

    save(radial(128, 2.2), "vfx/glow.png")
    save(radial(128, 1.0), "vfx/soft.png")
    smoke = radial(128, 1.4)
    n = (tileable_noise(128, 4) * 0.7 + 0.3)
    sa = np.asarray(smoke, dtype=float)
    sa[..., 3] *= n
    save(Image.fromarray(sa.astype(np.uint8), "RGBA"), "vfx/smoke.png")
    # estrela de 4 pontas
    st = Image.new("RGBA", (128, 128), (0, 0, 0, 0))
    ImageDraw.Draw(st).polygon([(64, 2), (74, 54), (126, 64), (74, 74), (64, 126), (54, 74), (2, 64), (54, 54)], fill=(255, 255, 255, 255))
    save(st.filter(ImageFilter.GaussianBlur(1.2)), "vfx/star.png")
    # anel de onda de choque
    ring = Image.new("RGBA", (256, 256), (0, 0, 0, 0))
    rd = ImageDraw.Draw(ring)
    for i, a in enumerate((255, 160, 80, 40)):
        rd.ellipse([8 + i * 3, 8 + i * 3, 248 - i * 3, 248 - i * 3], outline=(255, 255, 255, a), width=10 - i * 2)
    save(ring.filter(ImageFilter.GaussianBlur(1.5)), "vfx/ring.png")
    # linhas de velocidade radiais (overlay de tela cheia)
    W, H = 1280, 720
    sl = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    sd = ImageDraw.Draw(sl)
    cx, cy = W / 2, H / 2
    for _ in range(190):
        a = rng.uniform(0, math.tau)
        r0 = rng.uniform(260, 470)
        r1 = r0 + rng.uniform(260, 700)
        wdt = rng.uniform(1.5, 5.5)
        p1 = (cx + r0 * math.cos(a), cy + r0 * 0.78 * math.sin(a))
        p2 = (cx + r1 * math.cos(a), cy + r1 * 0.78 * math.sin(a))
        sd.line([p1, p2], fill=(255, 255, 255, rng.randint(150, 255)), width=int(wdt))
    save(sl.filter(ImageFilter.GaussianBlur(0.6)), "vfx/speedlines.png")
    # rastro diagonal
    sh = Image.new("RGBA", (512, 64), (0, 0, 0, 0))
    ImageDraw.Draw(sh).polygon([(0, 32), (460, 4), (512, 32), (460, 60)], fill=(255, 255, 255, 255))
    save(sh.filter(ImageFilter.GaussianBlur(3)), "vfx/slash.png")


# -------------------------------------------------------------- onomatopeias
def _glow(img: Image.Image, radius: float = 6.0, boost: float = 1.0) -> Image.Image:
    """Soma um halo borrado ao desenho (visual de brilho para blend aditivo)."""
    base = img.copy()
    halo = img.filter(ImageFilter.GaussianBlur(radius))
    a = np.asarray(halo, dtype=np.float32)
    b = np.asarray(base, dtype=np.float32)
    out = np.clip(a * 0.9 * boost + b, 0, 255).astype(np.uint8)
    return Image.fromarray(out, "RGBA")


def gen_omni() -> None:
    """Motivos da Dimensão Omnisférica (Metavisão): quebra-cabeça, gelo, cobra, corvo, rosa com espinhos,
    círculo dourado e losango (quadriculado). Brancos com halo; a cor vem do material."""
    S = 256
    W = (255, 255, 255, 255)

    def canvas():
        im = Image.new("RGBA", (S, S), (0, 0, 0, 0))
        return im, ImageDraw.Draw(im)

    # quebra-cabeça (peça com 4 encaixes)
    im, d = canvas()
    d.rectangle((78, 78, 178, 178), outline=W, width=7)
    for cx, cy, dx, dy in ((128, 78, 0, -1), (128, 178, 0, 1), (78, 128, -1, 0), (178, 128, 1, 0)):
        ox, oy = cx + dx * 16, cy + dy * 16
        d.ellipse((ox - 17, oy - 17, ox + 17, oy + 17), outline=W, width=7)
    save(_glow(im), "vfx/omni_puzzle.png")

    # gelo (floco de seis braços com ramos)
    im, d = canvas()
    for k in range(6):
        a = math.radians(60 * k)
        ex, ey = 128 + math.cos(a) * 100, 128 + math.sin(a) * 100
        d.line((128, 128, ex, ey), fill=W, width=7)
        for t in (0.45, 0.72):
            bx, by = 128 + math.cos(a) * 100 * t, 128 + math.sin(a) * 100 * t
            for sgn in (-1, 1):
                b = a + sgn * math.radians(50)
                d.line((bx, by, bx + math.cos(b) * 28, by + math.sin(b) * 28), fill=W, width=5)
    d.polygon([(128 + math.cos(math.radians(60 * k + 30)) * 14, 128 + math.sin(math.radians(60 * k + 30)) * 14) for k in range(6)], fill=W)
    save(_glow(im), "vfx/omni_ice.png")

    # cobra (S grosso com cabeça e olhos)
    im, d = canvas()
    pts = []
    for i in range(0, 61):
        t = i / 60.0
        x = 40 + t * 176
        y = 128 + math.sin(t * math.pi * 2.6) * 48
        pts.append((x, y))
    for i in range(len(pts) - 1):
        w = int(6 + 12 * (i / 60.0))
        d.line((pts[i], pts[i + 1]), fill=W, width=w)
    hx, hy = pts[-1]
    d.ellipse((hx - 16, hy - 14, hx + 22, hy + 14), fill=W)
    d.polygon([(hx + 20, hy), (hx + 40, hy - 6), (hx + 40, hy + 6)], fill=W)
    d.ellipse((hx + 2, hy - 8, hx + 9, hy - 1), fill=(0, 0, 0, 0))
    save(_glow(im), "vfx/omni_snake.png")

    # corvo (silhueta em voo)
    im, d = canvas()
    d.polygon([(128, 120), (40, 70), (84, 128), (60, 150), (120, 140)], fill=W)       # asa esquerda
    d.polygon([(128, 120), (216, 70), (172, 128), (196, 150), (136, 140)], fill=W)    # asa direita
    d.ellipse((108, 108, 148, 168), fill=W)                                          # corpo
    d.ellipse((112, 88, 144, 120), fill=W)                                           # cabeça
    d.polygon([(122, 98), (134, 98), (128, 76)], fill=W)                             # bico
    d.polygon([(118, 160), (138, 160), (128, 206)], fill=W)                          # cauda
    d.ellipse((121, 98, 126, 103), fill=(0, 0, 0, 0))
    save(_glow(im), "vfx/omni_raven.png")

    # rosa com espinhos
    im, d = canvas()
    d.line((128, 118, 128, 232), fill=W, width=9)
    for y, sgn in ((150, -1), (180, 1), (208, -1)):
        d.polygon([(128, y), (128 + sgn * 30, y - 16), (128, y - 12)], fill=W)       # espinhos
    d.line((128, 190, 168, 170), fill=W, width=6)
    d.ellipse((160, 150, 194, 176), outline=W, width=5)                              # folha
    for r, wdt in ((52, 7), (38, 7), (24, 7), (11, 7)):
        d.ellipse((128 - r, 76 - r, 128 + r, 76 + r), outline=W, width=wdt)
    for k in range(5):
        a = math.radians(72 * k - 90)
        d.arc((128 - 56 + math.cos(a) * 6, 76 - 56 + math.sin(a) * 6, 128 + 56 + math.cos(a) * 6, 76 + 56 + math.sin(a) * 6),
              math.degrees(a) - 30, math.degrees(a) + 30, fill=W, width=8)
    save(_glow(im), "vfx/omni_rose.png")

    # círculo dourado (anéis + raios)
    im, d = canvas()
    for r, wdt in ((100, 7), (72, 5), (44, 7), (16, 14)):
        d.ellipse((128 - r, 128 - r, 128 + r, 128 + r), outline=W, width=wdt)
    for k in range(12):
        a = math.radians(30 * k)
        d.line((128 + math.cos(a) * 50, 128 + math.sin(a) * 50, 128 + math.cos(a) * 98, 128 + math.sin(a) * 98), fill=W, width=3)
    save(_glow(im), "vfx/omni_circle.png")

    # losango / quadrado girado (quadriculado)
    im, d = canvas()
    d.polygon([(128, 36), (220, 128), (128, 220), (36, 128)], outline=W, width=8)
    d.polygon([(128, 78), (178, 128), (128, 178), (78, 128)], fill=W)
    save(_glow(im), "vfx/omni_diamond.png")


def gen_ono() -> None:
    kana = {"don": "ドン", "go": "ゴッ", "ba": "バッ", "zudon": "ズドン", "shu": "シュッ", "dododo": "ドドド", "kiin": "キィン",
            "gogogo": "ゴゴゴ", "baki": "バキッ", "paan": "パァン", "hyu": "ヒュッ", "zaa": "ザァ"}
    latin = {"bonk": "BONK!", "gong": "GONG!"}
    for key, txt in list(kana.items()) + list(latin.items()):
        f = font(CJK, 230, 0) if key in kana else font(INTER, 190)
        img = Image.new("RGBA", (1024, 420), (0, 0, 0, 0))
        d = ImageDraw.Draw(img)
        d.text((512, 210), txt, font=f, fill=(0, 0, 0, 255), anchor="mm", stroke_width=34, stroke_fill=(0, 0, 0, 255))
        d.text((512, 210), txt, font=f, fill=(255, 255, 255, 255), anchor="mm", stroke_width=6, stroke_fill=(255, 255, 255, 255))
        bbox = img.getbbox()
        if bbox:
            img = img.crop(bbox)
        save(img, f"ono/{key}.png")


# -------------------------------------------------------- ícones do aplicativo
def gen_app_icons() -> None:
    def ball_icon(size: int, bg: bool) -> Image.Image:
        img = gradient(size, size, (20, 36, 96, 255), (6, 10, 30, 255)) if bg else Image.new("RGBA", (size, size), (0, 0, 0, 0))
        d = ImageDraw.Draw(img)
        r = size * (0.30 if not bg else 0.34)
        cx = cy = size / 2
        if bg:
            d.polygon([(0, size * 0.78), (size, size * 0.62), (size, size), (0, size)], fill=(18, 96, 44, 255))
            return img
        d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=(250, 250, 252, 255), outline=(20, 26, 50, 255), width=max(3, size // 60))
        pr = r * 0.42
        d.polygon([(cx + pr * math.cos(math.radians(a)), cy + pr * math.sin(math.radians(a))) for a in range(-90, 270, 72)], fill=(22, 26, 40, 255))
        for a in range(-90, 270, 72):
            px, py = cx + pr * math.cos(math.radians(a)), cy + pr * math.sin(math.radians(a))
            d.line([(px, py), (cx + r * 0.95 * math.cos(math.radians(a)), cy + r * 0.95 * math.sin(math.radians(a)))], fill=(22, 26, 40, 255), width=max(3, size // 70))
        f = font(INTER, int(size * 0.14))
        d.text((cx, cy + r + size * 0.12), "STRIKE", font=f, fill=(255, 255, 255, 255), anchor="mm", stroke_width=max(2, size // 90), stroke_fill=(20, 30, 80, 255))
        return img
    fg, bgi = ball_icon(432, False), ball_icon(432, True)
    save(fg, "app/adaptive_fg_432.png")
    save(bgi, "app/adaptive_bg_432.png")
    full = bgi.copy()
    full.alpha_composite(fg)
    save(full.resize((192, 192), Image.LANCZOS), "app/main_192.png")
    save(full.resize((512, 512), Image.LANCZOS), "app/icon_512.png")
    full.resize((128, 128), Image.LANCZOS).save(ROOT / "game" / "icon.png")


def main() -> int:
    args = sys.argv[1:]
    if args not in ([], ["--characters-only"]):
        print("Uso: python3 tools/gen_art.py [--characters-only]", file=sys.stderr)
        return 2
    characters_only = args == ["--characters-only"]
    if not characters_only and OUT.exists():
        shutil.rmtree(OUT)
    chars, _, _ = roster.build_all()
    flat = []
    for c in chars:
        v = c["visual"]
        flat.append(dict(id=c["id"], rarity=c["rarity"], hair=v["hair"], hc=v["hair_color"], hc2=v["hair_accent"], eyes=v["eye_color"],
                         eyes2=v["eye_color2"], skin=v["skin"], aura=v["aura"], glasses=v["glasses"], kit=v["kit"], num=c["number"]))
    if characters_only:
        gen_faces(flat)
        gen_portraits(flat)
        print(f"OK: {len(flat)} rostos e retratos")
        return 0
    gen_field(); gen_kits(); gen_faces(flat); gen_portraits(flat); gen_frames(); gen_icons(); gen_ui(); gen_vfx(); gen_omni(); gen_ono(); gen_app_icons()
    FONT_DIR.mkdir(parents=True, exist_ok=True)
    if INTER.exists():
        shutil.copy(INTER, FONT_DIR / "Inter-ExtraBold.otf")
    n = sum(1 for _ in OUT.rglob("*.png"))
    size = sum(p.stat().st_size for p in OUT.rglob("*.png")) / 1e6
    print(f"OK: {n} texturas, {size:.1f} MB")
    return 0


if __name__ == "__main__":
    sys.exit(main())
