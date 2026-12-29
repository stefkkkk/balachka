"""Run the addon's real Lua in the stand-in client and paint its window with the real fonts and textures."""
import base64
import math
import re
import zlib
from functools import lru_cache
from pathlib import Path
from lupa.lua51 import LuaRuntime
from PIL import Image, ImageChops, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
ADDON = ROOT / "Balachka"
ART = ROOT / "tools/art"
Z = 2  # pixels per UI unit
TOKEN = re.compile(r"\|c([0-9a-fA-F]{8})|(\|r)|\|T([^|]*)\|t|\|H[^|]*\|h|\|h|(\|\|)|([^|])", re.S)


def path(p):
    # The game's own files are not ours to keep in the repository: without tools/art/ (see README) stand-ins are used.
    if not p.startswith("Interface\\AddOns\\"):
        if p.startswith("Fonts\\"):
            f = ART / p.replace("\\", "/")
            return f if f.exists() else ADDON / "Media/IBMPlexSans-Medium.ttf"
        return ART / "Interface" / (p.split("\\", 1)[1].replace("\\", "/").lower() + ".png")
    return ADDON / p.split("Balachka\\", 1)[1].replace("\\", "/")


@lru_cache(None)
def font(p, size):
    return ImageFont.truetype(str(path(p)), size)


@lru_cache(None)
def texture(p):
    if not path(p).exists():
        return Image.new("RGBA", (32, 32), (128, 128, 128, 255))
    return Image.open(path(p)).convert("RGBA")


@lru_cache(20000)
def layout(text, fpath, size, width, spacing, indent=0):
    """Lines of (x, kind, value, colour) in UI units, plus the size of the block."""
    f = font(fpath, round(size * Z))
    colour, words, word, ww = None, [], [], 0.0

    def flush(sep):
        nonlocal word, ww
        words.append((word, ww, sep))
        word, ww = [], 0.0
    for m in TOKEN.finditer(text):
        c, r, tex, bar, ch = m.groups()
        if c:
            colour = tuple(int(c[i:i + 2], 16) for i in (2, 4, 6))
        elif r:
            colour = None
        elif tex:
            n = (tex + ":0").split(":")
            s = float(n[2]) or float(n[1])  # the width; 0: as the height
            word.append(("T", tex, None, s)); ww += s
        elif bar or ch:
            ch = "|" if bar else ch
            if ch in " \n":
                flush(ch)
            else:
                w = f.getlength(ch) / Z
                word.append(("C", ch, colour, w)); ww += w
    flush("")
    space, lines, line, x, widest = f.getlength(" ") / Z, [], [], 0.0, 0.0
    for word, ww, sep in words:
        if width and line and x + ww > width + .01:
            lines.append(line); line, x = [], indent
        for kind, v, col, w in word:
            if width and x + w > width + .01 and line:
                lines.append(line); line, x = [], indent
            line.append((x, kind, v, col)); x += w
            widest = max(widest, x)
        if sep == "\n":
            lines.append(line); line, x = [], 0.0
        else:
            x += space
    lines.append(line)
    lh = size * 1.3
    return lines, widest, len(lines) * lh + (len(lines) - 1) * spacing, lh


class Client:
    def __init__(self, db=None):
        self.lua = LuaRuntime(encoding="utf-8", unpack_returned_tuples=True)
        lt = self.lua.table_from({
            "measure": lambda t, f, s, w, sp: layout(t, f, s, w, sp)[1:3],
            "b64": lambda s: s, "unzip": lambda s: self.unzip(s),
        })
        self.lua.execute((ROOT / "tools/sim.lua").read_text(), lt)
        self.g = self.lua.globals()
        self.sim = self.g.sim
        if db:
            self.lua.execute(db)
        ns = self.lua.table()
        load = self.lua.eval("function(src, name, ns) return assert(loadstring(src, '@' .. name))('Balachka', ns) end")
        for line in (ADDON / "Balachka.toc").read_text().splitlines():
            if line.endswith(".lua"):
                load((ADDON / line).read_text(), line, ns)
        self.ns = ns
        self.sim.fire("ADDON_LOADED", "Balachka")
        self.sim.fire("PLAYER_LOGIN")
        self.sim.frame()

    def unzip(self, s):
        return self.lua.table_from(list(zlib.decompress(base64.b64decode(s))))

    def run(self, code):
        return self.lua.execute("local ns, sim = Balachka, sim\n" + code)

    def shot(self, name, box=None, bg=None):
        W, H = int(self.g.UIParent.w), int(self.g.UIParent.h)
        img = (bg or Image.new("RGB", (W * Z, H * Z), (70, 82, 74))).convert("RGBA").resize((W * Z, H * Z))

        def rgb(t, a=1.0):
            return (round(t[1] * 255), round(t[2] * 255), round(t[3] * 255), round(255 * a))

        def emit(r, l, b, w, h, alpha, cl, cb, cw, ch):
            nonlocal img
            x0, y0, x1, y1 = round(l * Z), round((H - b - h) * Z), round((l + w) * Z), round((H - b) * Z)
            clip = (0, 0, W * Z, H * Z) if cl is None else tuple(round(v * Z) for v in (cl, H - cb - ch, cl + cw, H - cb))
            if alpha <= 0 or x1 <= clip[0] or x0 >= clip[2] or y1 <= clip[1] or y0 >= clip[3]:
                return
            pad = 40
            ox, oy = x0 - pad, y0 - pad
            lay = Image.new("RGBA", (x1 - x0 + 2 * pad, y1 - y0 + 2 * pad), (0, 0, 0, 0))
            if r.kind == "Texture":
                size = (max(1, x1 - x0), max(1, y1 - y0))
                if r.solid:
                    tile = Image.new("RGBA", size, rgb(r.color))
                else:
                    tile = texture(r.file)
                    if r.wrap and r.coords:  # repeated along v, in the order UL LL UR LR
                        c = [r.coords[i] for i in range(1, len(r.coords) + 1)]
                        if len(c) == 4:
                            c = [c[0], c[2], c[0], c[3], c[1], c[2], c[1], c[3]]
                        n = max(1, math.ceil(max(c[1::2])))
                        tall = Image.new("RGBA", (tile.width, tile.height * n))
                        for i in range(n):
                            tall.paste(tile, (0, i * tile.height))
                        q = [(c[i] * tile.width, c[i + 1] * tile.height) for i in (0, 2, 6, 4)]
                        tile = tall.transform(size, Image.QUAD, [v for p in q for v in p], Image.BICUBIC)
                    elif r.tile:
                        one = tile.resize((tile.width * Z, tile.height * Z), Image.LANCZOS)
                        tile = Image.new("RGBA", size)
                        for x in range(0, size[0], one.width):
                            for y in range(0, size[1], one.height):
                                tile.paste(one, (x, y))
                    elif r.coords:
                        c = [r.coords[i] for i in (1, 2, 3, 4)]
                        tile = tile.crop((c[0] * tile.width, c[2] * tile.height, c[1] * tile.width, c[3] * tile.height))
                    tile = nine(tile, size, int(r.slice)) if r.slice else tile.resize(size, Image.LANCZOS)
                    if r.color:
                        tile = ImageChops.multiply(tile, Image.new("RGBA", size, rgb(r.color)))
                lay.paste(tile, (pad, pad))
            elif len(r.messages or []) if r.kind == "ScrollingMessageFrame" else False:
                y = pad + h * Z  # as in the game: the newest line stands at the bottom
                for i in range(len(r.messages) - (r.offset or 0), 0, -1):
                    m = r.messages[i]
                    tall = layout(m[1], r.font, r.size, w, r.spacing or 0, r.indent or 0)[2] + (r.spacing or 0)
                    if y - tall * Z < pad:
                        break
                    y -= tall * Z
                    paint(lay, m[1], r, pad, y, w, rgb({1: m[2], 2: m[3], 3: m[4]}))
            else:
                text = r.text or ""
                nowrap = r.nowrap or r.kind == "EditBox"
                block = layout(text, r.font, r.size, 0 if nowrap else w, r.spacing or 0)
                y = pad + (h - block[2]) * Z / 2
                if nowrap and block[1] > w + .5:
                    while text and layout(text + "…", r.font, r.size, 0, 0)[1] > w:
                        text = text[:-1]
                    text += "…"
                paint(lay, text, r, pad, y, 0 if nowrap else w, rgb(r.color))
            if alpha < 1:
                lay.putalpha(lay.getchannel("A").point(lambda v: round(v * alpha)))
            cx0, cy0, cx1, cy1 = max(clip[0], ox), max(clip[1], oy), min(clip[2], ox + lay.width), min(clip[3], oy + lay.height)
            if cx1 > cx0 and cy1 > cy0:
                img.alpha_composite(lay.crop((cx0 - ox, cy0 - oy, cx1 - ox, cy1 - oy)), (cx0, cy0))

        self.sim.frame()
        self.sim.draw(emit)
        if box:
            l, b, w, h = box
            img = img.crop((int(l * Z), int((H - b - h) * Z), int((l + w) * Z), int((H - b) * Z)))
        img.convert("RGB").save(name)


def paint(lay, text, r, x, y, w, colour):
    lines, _, _, lh = layout(text, r.font, r.size, w, r.spacing or 0, r.indent or 0)
    d, f = ImageDraw.Draw(lay), font(r.font, round(r.size * Z))
    top = y
    for line in lines:
        for gx, kind, v, col in line:
            if kind == "C":
                d.text((x + gx * Z, y + lh * Z * .78), v, col or colour, font=f, anchor="ls")
            else:
                p = v.split(":")
                s = int(float(p[1]) * Z)
                if len(p) > 2 and float(p[2]) not in (0, float(p[1])):  # an empty place
                    continue
                em = texture(p[0]).crop((int(p[7]), int(p[9]), int(p[8]), int(p[10]))).resize((s, s), Image.LANCZOS)
                if len(p) > 13:  # the colour of an inline picture
                    em = ImageChops.multiply(em, Image.new("RGBA", em.size, (int(p[11]), int(p[12]), int(p[13]), 255)))
                lay.alpha_composite(em, (round(x + gx * Z), round(y + (lh * Z - s) / 2)))
        y += (lh + (r.spacing or 0)) * Z
    return y - top


def nine(src, size, m):
    out = Image.new("RGBA", size, (0, 0, 0, 0))
    w, h = src.size
    M = min(m * Z, size[0] // 2, size[1] // 2)
    sx, sy = (0, m, w - m, w), (0, m, h - m, h)
    dx, dy = (0, M, size[0] - M, size[0]), (0, M, size[1] - M, size[1])
    for i in range(3):
        for j in range(3):
            a, b = dx[i + 1] - dx[i], dy[j + 1] - dy[j]
            if a > 0 and b > 0:
                box = (sx[i], sy[j], sx[i + 1], sy[j + 1])
                if box[2] <= box[0]: box = (w // 2 - 1, box[1], w // 2 + 1, box[3])
                if box[3] <= box[1]: box = (box[0], h // 2 - 1, box[2], h // 2 + 1)
                out.paste(src.resize((a, b), Image.LANCZOS, box=box), (dx[i], dy[j]))
    return out
