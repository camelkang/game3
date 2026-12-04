#!/usr/bin/env python3
"""바리케이드 (횡스크롤용, 32×22, 4프레임: 멀쩡, 금 감, 부서짐, 무너짐).

옆에서 본 모습. 왼쪽이 생존자 쪽, 오른쪽에서 좀비가 온다.
아래는 모래주머니 세 개, 그 위에 세운 나무 문짝(각목으로 X자 못질)과 쇼핑 카트.
부품마다 따로 그려 검은 테두리를 두르고, 뒤에서 앞 순서로 겹친다 (제미나이 그림과 같은 굵은 외곽선).
실행: python3 tools/draw_barricade.py
"""
import os
import sys

from PIL import Image, ImageDraw

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import draw_art as da  # noqa: E402

W, H = 32, 22
OUT = (24, 20, 26, 255)
SAND, SAND_L, SAND_D = (176, 150, 104, 255), (204, 182, 134, 255), (128, 104, 72, 255)
WOOD, WOOD_L, WOOD_D = (104, 70, 46, 255), (132, 92, 60, 255), (70, 46, 32, 255)
METAL, METAL_L, METAL_D = (120, 128, 140, 255), (168, 176, 186, 255), (78, 84, 96, 255)
PLANK, PLANK_L = (200, 150, 92, 255), (232, 196, 140, 255)
RED = (150, 40, 34, 255)
CLEAR = (0, 0, 0, 0)


def layer():
    return Image.new("RGBA", (W, H), CLEAR)


def outline(im):
    """투명 칸 중 그림과 맞닿은 칸을 테두리 색으로"""
    out = im.copy()
    px = im.load()
    for y in range(H):
        for x in range(W):
            if px[x, y][3]:
                continue
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                nx, ny = x + dx, y + dy
                if 0 <= nx < W and 0 <= ny < H and px[nx, ny][3] and px[nx, ny] != OUT:
                    out.putpixel((x, y), OUT)
                    break
    return out


def sandbag(im, x, y, w=9, h=5, torn=False):
    d = ImageDraw.Draw(im)
    d.rounded_rectangle([x, y, x + w - 1, y + h - 1], radius=2, fill=SAND)
    d.line([x + 2, y, x + w - 3, y], fill=SAND_L)
    d.line([x + 1, y + h - 1, x + w - 2, y + h - 1], fill=SAND_D)
    d.point([(x + w // 2, y + 1), (x + w // 2, y + 2)], fill=SAND_D)       # 묶은 자리
    if torn:
        d.point([(x + 2, y + 2), (x + 3, y + 3), (x + 2, y + 4)], fill=SAND_D)


def door(im, x, y, w, h, gone=()):
    """세로 판자 문짝. gone: 빠진 판자 번호"""
    d = ImageDraw.Draw(im)
    for i in range(w // 3):
        if i in gone:
            continue
        px = x + i * 3
        d.rectangle([px, y, px + 1, y + h - 1], fill=WOOD)
        d.line([px, y, px, y + h - 1], fill=WOOD_L)
        d.point([(px + 1, y + 1), (px + 1, y + h - 2)], fill=METAL_D)      # 못
    d.line([x, y + h // 2, x + w - 2, y + h // 2], fill=WOOD_D)           # 가로 띠


def cart(im, x, y, tipped=False):
    """쇼핑 카트 (철망). tipped 면 옆으로 넘어짐"""
    d = ImageDraw.Draw(im)
    if not tipped:
        d.rectangle([x, y, x + 10, y + 6], outline=METAL)
        for i in range(2, 10, 2):
            d.line([x + i, y + 1, x + i, y + 5], fill=METAL_D)
        d.line([x + 1, y + 3, x + 9, y + 3], fill=METAL_D)
        d.line([x, y, x + 10, y], fill=METAL_L)
        d.line([x + 10, y - 2, x + 10, y], fill=METAL_L)                   # 손잡이
        d.line([x + 2, y + 7, x + 8, y + 7], fill=METAL_D)
        d.point([(x + 2, y + 8), (x + 8, y + 8)], fill=OUT)                # 바퀴
    else:
        d.rectangle([x, y, x + 6, y + 9], outline=METAL)
        for j in range(2, 9, 2):
            d.line([x + 1, y + j, x + 5, y + j], fill=METAL_D)
        d.point([(x + 7, y + 2), (x + 7, y + 7)], fill=OUT)


def plank(im, a, b, col=None):
    """각목: 문짝보다 밝은 새 나무"""
    d = ImageDraw.Draw(im)
    d.line([a, b], fill=col or PLANK, width=2)
    d.line([(a[0], a[1] - 1), (b[0], b[1] - 1)], fill=PLANK_L)


def stack(parts):
    out = layer()
    for p in parts:
        out.alpha_composite(outline(p))
    return out


def barricade(k):
    """k: 0 멀쩡, 1 금 감, 2 부서짐, 3 무너짐"""
    parts = []
    if k <= 2:
        back = layer()
        door(back, 3, 3 if k == 0 else 5, 16, 13 if k == 0 else 11, gone=() if k == 0 else ((2,) if k == 1 else (1, 3)))
        parts.append(back)
        c = layer()
        if k < 2:
            cart(c, 18, 8)
        else:
            cart(c, 21, 7, tipped=True)
        parts.append(c)
    if k == 0:
        top = layer()
        plank(top, (2, 5), (18, 13))
        plank(top, (2, 13), (18, 5))
        parts.append(top)
    elif k == 1:
        top = layer()
        plank(top, (2, 13), (18, 7))
        parts.append(top)
        d = ImageDraw.Draw(parts[0])
        d.line([(9, 7), (10, 9), (9, 11)], fill=OUT)                     # 금
    bags = layer()
    if k < 3:
        sandbag(bags, 1, 16)
        sandbag(bags, 11, 16, torn=k >= 2)
        sandbag(bags, 21, 16, w=10 if k < 2 else 8)
        if k == 0:
            sandbag(bags, 6, 12, w=8, h=5)
    else:
        sandbag(bags, 2, 17, torn=True)
        sandbag(bags, 14, 18, w=8, h=4, torn=True)
        rubble = layer()
        plank(rubble, (6, 19), (24, 16))
        d = ImageDraw.Draw(rubble)
        d.rectangle([24, 17, 29, 20], outline=METAL)
        d.line([25, 18, 28, 18], fill=METAL_D)
        parts.append(rubble)
    parts.append(bags)
    im = stack(parts)
    if k >= 1:                                                            # 작은 핏자국 (13세 기준: 점 몇 개)
        for p in ([(27, 15)] if k == 1 else [(26, 14), (8, 15), (27, 20)]):
            if im.getpixel(p)[3]:
                im.putpixel(p, RED)
    return im


def main():
    da.save("barricade", [(None, [barricade(k) for k in range(4)], 100)])


if __name__ == "__main__":
    main()
