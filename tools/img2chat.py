"""Turn a picture (stdin) into the text code that Balachka sends and draws (stdout)."""
import base64
import io
import sys
import zlib
from PIL import Image, ImageOps

LIMIT = 220 * 40  # Net.lua: CHUNK * MAX_CHUNKS


def encode(data: bytes, side: int = 80) -> str:
    src = ImageOps.exif_transpose(Image.open(io.BytesIO(data))).convert("RGBA")
    back = Image.new("RGBA", src.size, (39, 43, 50, 255))
    src = Image.alpha_composite(back, src).convert("RGB")
    im = src.copy()
    im.thumbnail((side, side), Image.LANCZOS)
    q = im.quantize(16, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE)
    w, h = q.size
    px = q.tobytes()
    n = max(px) + 1
    raw = bytearray([w, h, n]) + bytes(q.getpalette()[: n * 3]).ljust(n * 3, b"\0")
    for y in range(h):
        row = px[y * w:(y + 1) * w] + b"\0"
        raw += bytes(row[x] << 4 | row[x + 1] for x in range(0, w, 2))
    return "BAL1" + base64.b64encode(zlib.compress(bytes(raw), 9)).decode()


if __name__ == "__main__":
    code = encode(sys.stdin.buffer.read())
    assert len(code) - 4 <= LIMIT, "too large"
    print(code, end="")
