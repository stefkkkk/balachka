"""Draw the addon's textures (Media/*.tga) and generate Emoji.lua from tools/assets/emoji."""
import math
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
MEDIA = ROOT / "Balachka/Media"
EMOJI = [
    ("smile", "1f642"), ("grin", "1f600"), ("joy", "1f602"), ("rofl", "1f923"), ("wink", "1f609"),
    ("love", "1f60d"), ("cool", "1f60e"), ("think", "1f914"), ("neutral", "1f610"), ("eyeroll", "1f644"),
    ("grimace", "1f62c"), ("sad", "1f622"), ("sob", "1f62d"), ("angry", "1f621"), ("scream", "1f631"),
    ("sleep", "1f634"), ("mindblown", "1f92f"), ("party", "1f973"), ("ok", "1f44c"), ("up", "1f44d"),
    ("down", "1f44e"), ("wave", "1f44b"), ("pray", "1f64f"), ("strong", "1f4aa"), ("deal", "1f91d"),
    ("fire", "1f525"), ("heart", "2764"), ("broken", "1f494"), ("tada", "1f389"), ("skull", "1f480"),
    ("swords", "2694"), ("shield", "1f6e1"), ("bow", "1f3f9"), ("mage", "1f9d9"), ("dragon", "1f409"),
    ("gold", "1f4b0"), ("beer", "1f37a"), ("yes", "2705"), ("no", "274c"), ("ua", "1f1fa-1f1e6"),
]
CELL, SHEET = 64, 512


def save(img, name):
    img.save(MEDIA / f"{name}.tga", compression="tga_rle")


def shape(size, draw_fn):
    big = Image.new("L", (size * 8, size * 8), 0)
    draw_fn(ImageDraw.Draw(big), size * 8)
    out = Image.new("RGBA", (size, size), (255, 255, 255, 0))
    out.putalpha(big.resize((size, size), Image.LANCZOS))
    return out


def main():
    sheet = Image.new("RGBA", (SHEET, SHEET), (0, 0, 0, 0))
    for i, (_, code) in enumerate(EMOJI):
        im = Image.open(ROOT / f"tools/assets/emoji/{code}.png").convert("RGBA").resize((60, 60), Image.LANCZOS)
        sheet.paste(im, (i % 8 * CELL + 2, i // 8 * CELL + 2))
    save(sheet, "emoji")

    save(shape(32, lambda d, s: d.rounded_rectangle((0, 0, s - 1, s - 1), s * 10 // 32, 255)), "rounded")
    save(shape(16, lambda d, s: d.ellipse((0, 0, s - 1, s - 1), 255)), "pill")
    save(shape(64, lambda d, s: d.ellipse((0, 0, s - 1, s - 1), 255)), "circle")

    def line(d, s, pts, w=0.09):
        w = int(s * w)
        p = [(x * s, y * s) for x, y in pts]
        d.line(p, 255, w, joint="curve")
        for x, y in p:
            d.ellipse((x - w / 2, y - w / 2, x + w / 2, y + w / 2), 255)

    def smile(d, s):
        d.ellipse((s * .06, s * .06, s * .94, s * .94), outline=255, width=int(s * .09))
        for x in (.35, .65):
            d.ellipse((s * (x - .06), s * .34, s * (x + .06), s * .46), 255)
        d.arc((s * .28, s * .32, s * .72, s * .74), 25, 155, 255, int(s * .09))

    def image(d, s):
        d.rounded_rectangle((s * .06, s * .14, s * .94, s * .86), s * .12, outline=255, width=int(s * .09))
        d.ellipse((s * .24, s * .28, s * .40, s * .44), 255)
        line(d, s, [(.14, .76), (.40, .54), (.54, .66), (.72, .44), (.88, .62)])

    def letter(sign):
        def fn(d, s):
            font = ImageFont.truetype(str(MEDIA / "IBMPlexSans-SemiBold.ttf"), int(s * .82))
            d.text((s * .34, s * .84), "A", 255, font=font, anchor="ms")
            line(d, s, [(.70, .40), (.96, .40)])
            if sign == "+":
                line(d, s, [(.83, .27), (.83, .53)])
        return fn

    def pencil(d, s):
        line(d, s, [(.14, .86), (.20, .62), (.68, .14), (.86, .32), (.38, .80), (.14, .86)])

    save(shape(64, smile), "smile")
    save(shape(64, image), "image")
    save(shape(64, letter("+")), "textplus")
    save(shape(64, letter("-")), "textminus")
    def reply(d, s):
        line(d, s, [(.40, .20), (.12, .46), (.40, .72)])
        line(d, s, [(.12, .46), (.62, .46), (.80, .54), (.88, .72), (.88, .84)])

    save(shape(64, lambda d, s: (line(d, s, [(.12, .5), (.88, .5)], .12), line(d, s, [(.5, .12), (.5, .88)], .12))), "plus")
    def search(d, s):
        d.ellipse((s * .08, s * .08, s * .70, s * .70), outline=255, width=int(s * .10))
        line(d, s, [(.62, .62), (.90, .90)], .11)

    save(shape(32, lambda d, s: (line(d, s, [(.15, .9), (.9, .15)], .10), line(d, s, [(.55, .9), (.9, .55)], .10))), "corner")
    def bubble(d, s):
        d.rounded_rectangle((s * .06, s * .12, s * .94, s * .74), s * .16, 255)
        d.polygon([(s * .22, s * .66), (s * .50, s * .66), (s * .22, s * .94)], 255)

    def at(d, s):
        font = ImageFont.truetype(str(MEDIA / "IBMPlexSans-SemiBold.ttf"), int(s * .95))
        d.text((s * .5, s * .52), "@", 255, font=font, anchor="mm")

    def gear(d, s):
        for k in range(8):
            a = math.pi * k / 4
            line(d, s, [(.5 + .28 * math.cos(a), .5 + .28 * math.sin(a)), (.5 + .43 * math.cos(a), .5 + .43 * math.sin(a))], .15)
        d.ellipse((s * .17, s * .17, s * .83, s * .83), 255)
        d.ellipse((s * .35, s * .35, s * .65, s * .65), 0)

    save(shape(64, lambda d, s: [line(d, s, [(.12, y), (x, y)], .11) for x, y in ((.88, .22), (.70, .5), (.50, .78))]), "compact")
    save(shape(64, lambda d, s: [line(d, s, p, .11) for p in ([(.54, .14), (.86, .14), (.86, .46)], [(.86, .14), (.58, .42)], [(.14, .54), (.14, .86), (.46, .86)], [(.14, .86), (.42, .58)])]), "expand")
    save(shape(64, gear), "gear")
    save(shape(64, bubble), "bubble")
    save(shape(64, at), "at")
    save(shape(64, search), "search")
    save(shape(64, reply), "reply")
    save(shape(64, pencil), "pencil")
    save(shape(64, lambda d, s: line(d, s, [(.14, .5), (.86, .5)], .11)), "minus")
    save(shape(64, lambda d, s: line(d, s, [(.15, .35), (.5, .70), (.85, .35)], .11)), "down")
    save(shape(64, lambda d, s: (line(d, s, [(.16, .16), (.84, .84)], .12), line(d, s, [(.84, .16), (.16, .84)], .12))), "close")

    names = ", ".join(f'"{n}"' for n, _ in EMOJI)
    (ROOT / "Balachka/Emoji.lua").write_text(f"""-- Generated by tools/build_assets.py: the emoji of Media/emoji.tga, in sheet order.
local _, ns = ...

ns.EMOJI = {{ {names} }}

local index = {{}}
for i, name in ipairs(ns.EMOJI) do index[name] = i end

function ns.EmojiCoords(i)
    local x, y = (i - 1) % 8 * {CELL}, math.floor((i - 1) / 8) * {CELL}
    return x / {SHEET}, (x + {CELL}) / {SHEET}, y / {SHEET}, (y + {CELL}) / {SHEET}
end

function ns.EmojiMarkup(name)
    local i = index[name]
    if not i then return nil end
    local x, y = (i - 1) % 8 * {CELL}, math.floor((i - 1) / 8) * {CELL}
    return ("|T%semoji.tga:18:18:0:0:{SHEET}:{SHEET}:%d:%d:%d:%d|t"):format(ns.MEDIA, x, x + {CELL}, y, y + {CELL})
end
""", encoding="utf-8")


if __name__ == "__main__":
    main()
