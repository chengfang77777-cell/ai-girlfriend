"""画应用图标（窗口、任务栏、托盘共用）：玫瑰粉底上一颗白色的心。

    python tool/make_app_icon.py

写到 windows/runner/resources/app_icon.ico，含 16~256 各种尺寸；小尺寸单独画，不靠缩小。
"""
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

OUT = Path(__file__).resolve().parent.parent / "windows/runner/resources/app_icon.ico"
SIZES = [16, 20, 24, 32, 40, 48, 64, 128, 256]


def heart(size: float, cx: float, cy: float) -> list[tuple[float, float]]:
    from math import cos, pi, sin

    points = []
    for i in range(240):
        t = i / 240 * 2 * pi
        x = 16 * sin(t) ** 3
        y = 13 * cos(t) - 5 * cos(2 * t) - 2 * cos(3 * t) - cos(4 * t)
        points.append((cx + x / 34 * size, cy - (y + 2.5) / 34 * size))
    return points


def icon(size: int) -> Image.Image:
    n = size * 8  # 先画大再缩，边缘才平滑
    base = Image.new("RGBA", (n, n))
    top, bottom = (255, 158, 176), (226, 78, 112)
    grad = Image.new("RGB", (1, n))
    for y in range(n):
        k = y / (n - 1)
        grad.putpixel((0, y), tuple(round(a + (b - a) * k) for a, b in zip(top, bottom)))
    mask = Image.new("L", (n, n))
    pad = n * (0.02 if size < 48 else 0.05)
    ImageDraw.Draw(mask).rounded_rectangle((pad, pad, n - pad, n - pad), radius=n * 0.235, fill=255)
    base.paste(grad.resize((n, n)), (0, 0), mask)
    span = n * (0.66 if size < 48 else 0.56)
    if size >= 48:  # 小图标上影子只会糊成一团
        shadow = Image.new("RGBA", (n, n))
        ImageDraw.Draw(shadow).polygon(heart(span, n / 2, n * 0.545), fill=(140, 24, 56, 110))
        base.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(n * 0.03)))
    ImageDraw.Draw(base).polygon(heart(span, n / 2, n * 0.51), fill=(255, 255, 255, 255))
    return base.resize((size, size), Image.LANCZOS)


if __name__ == "__main__":
    images = [icon(s) for s in SIZES]
    images[-1].save(OUT, format="ICO", sizes=[(s, s) for s in SIZES], append_images=images[:-1])
    print(OUT, OUT.stat().st_size // 1024, "KB")
