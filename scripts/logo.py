"""Draws docs/logo.png (512 x 512): a white and a black checker on green felt
inside a wooden frame, with two dice showing six and five (şeş-beş).

Usage: py -I scripts/logo.py
"""
import os

from PIL import Image, ImageDraw

S = 4  # supersampling
W = 512 * S
WOOD, FELT, DARK = (74, 44, 23), (31, 77, 58), (43, 25, 12)
TAN, RED = (201, 166, 107), (138, 51, 36)


def checker(d, cx, cy, r, fill, edge):
    d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=fill, outline=edge, width=5 * S)
    r2 = int(r * 0.66)
    d.ellipse([cx - r2, cy - r2, cx + r2, cy + r2], outline=edge, width=3 * S)


def die(d, x, y, size, n):
    d.rounded_rectangle([x, y, x + size, y + size], radius=size // 6, fill=(251, 247, 238), outline=(58, 42, 26), width=4 * S)
    q = size // 4
    spots = {
        5: [(1, 1), (3, 1), (2, 2), (1, 3), (3, 3)],
        6: [(1, 1), (3, 1), (1, 2), (3, 2), (1, 3), (3, 3)],
    }[n]
    r = size // 11
    for i, j in spots:
        cx, cy = x + i * q, y + j * q
        d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=(42, 26, 14))


def main():
    img = Image.new("RGB", (W, W), WOOD)
    d = ImageDraw.Draw(img)
    m = 36 * S
    d.rounded_rectangle([m, m, W - m, W - m], radius=18 * S, fill=FELT)
    # points along the top and bottom edges
    n = 6
    pw = (W - 2 * m) / n
    for i in range(n):
        x0 = m + i * pw
        col = TAN if i % 2 == 0 else RED
        d.polygon([(x0, m), (x0 + pw, m), (x0 + pw / 2, m + 150 * S)], fill=col)
        col = RED if i % 2 == 0 else TAN
        d.polygon([(x0, W - m), (x0 + pw, W - m), (x0 + pw / 2, W - m - 150 * S)], fill=col)
    checker(d, 168 * S, 256 * S, 70 * S, (247, 242, 231), (138, 122, 90))
    checker(d, 344 * S, 256 * S, 70 * S, (28, 28, 28), (107, 107, 107))
    die(d, 150 * S, 352 * S, 88 * S, 6)
    die(d, 274 * S, 352 * S, 88 * S, 5)
    img = img.resize((512, 512), Image.LANCZOS)
    out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "docs", "logo.png")
    img.save(out, optimize=True)
    print(os.path.normpath(out))


if __name__ == "__main__":
    main()
