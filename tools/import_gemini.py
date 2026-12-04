#!/usr/bin/env python3
"""제미나이로 만든 큰 도트 그림을 게임 크기 스프라이트로 바꾼다.

입력: art/reference/gemini/ 의 원본 그림 (survivors.png, zombies.png, shops.png, bg.png)
  - 배경은 마젠타(#ff00ff). 오른쪽 아래 제미나이 표시는 여기서 지운다.
출력: art/src/*.aseprite, art/export/*.png/.json (draw_art.py 와 같은 형식)

방법: 그림마다 칸을 나누고, 칸 하나를 게임 픽셀 하나로 줄인다. 칸 안에서 가장 많이 쓰인 색을 고르므로
번지지 않은 또렷한 도트가 된다. 마지막에 모든 그림을 같은 팔레트로 맞춘다.
실행: python3 tools/import_gemini.py   (Pillow, numpy, scipy 필요)
제미나이 원본을 새로 받았다면 먼저: python3 tools/import_gemini.py --clean <받은 그림 폴더>
  (오른쪽 아래 반투명 별 표시를 되돌려 지우고 art/reference/gemini/ 에 저장)
"""
import os
import sys

import numpy as np
from PIL import Image, ImageEnhance
from scipy import ndimage

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import draw_art as da  # noqa: E402  (팔레트와 저장 함수를 같이 쓴다)
import make_placeholders as mp  # noqa: E402

REF = os.path.join(mp.ROOT, "reference", "gemini")
SHEETS = ["survivors", "zombies", "shops", "bg", "scene"]
WM_OFFSET = 112   # 제미나이 별 표시 중심: 오른쪽 아래 모서리에서 112픽셀 안쪽
SAMPLE = "mode"   # 칸 색 고르기: mode(가장 흔한 색) 또는 median   # 제미나이 표시: 중심 x, y, 반지름 (2752×1536 그림 기준)


# ---------------------------------------------------------------- 공통
def load(name):
    a = np.asarray(Image.open(os.path.join(REF, name)).convert("RGB")).astype(np.int32)
    return a


def is_magenta(a):
    r, g, b = a[..., 0], a[..., 1], a[..., 2]
    return (r - g > 90) & (b - g > 90)


def _wm_alpha(a, r=64, size=56):
    """마젠타 바탕 위의 별 표시에서 별의 투명도 지도를 구한다. 별 = 흰색을 alpha 만큼 섞은 것."""
    H, W = a.shape[:2]
    cx, cy = W - WM_OFFSET, H - WM_OFFSET
    c = a[cy - r:cy + r, cx - r:cx + r].astype(np.float64)
    yy, xx = np.mgrid[-r:r, -r:r]
    d = np.sqrt(np.abs(xx + 0.5) / size) + np.sqrt(np.abs(yy + 0.5) / size)
    mag = (c[..., 0] > 200) & (c[..., 2] > 200)
    g0 = np.median(c[..., 1][mag & (d > 1.1)])
    al = np.clip((c[..., 1] - g0) / (255 - g0), 0, 1)
    al[d > 1.3] = 0
    al[~mag] = np.nan
    return al


def clean_watermark(src_dir):
    """src_dir 의 원본 다섯 장에서 별 표시를 지워 art/reference/gemini/ 에 저장한다.
    별이 마젠타 위에 있는 그림(zombies, bg)으로 투명도를 재고, 모든 그림에서 섞기를 되돌린다."""
    r = 64
    src = {n: np.asarray(Image.open(os.path.join(src_dir, n + ".png")).convert("RGB")) for n in SHEETS}
    al = np.nan_to_num(np.nanmax(np.stack([_wm_alpha(src["zombies"]), _wm_alpha(src["bg"])]), 0))[..., None]
    os.makedirs(REF, exist_ok=True)
    for n, a in src.items():
        a = a.astype(np.float64).copy()
        H, W = a.shape[:2]
        cx, cy = W - WM_OFFSET, H - WM_OFFSET
        c = a[cy - r:cy + r, cx - r:cx + r]
        c[:] = np.clip((c - 255 * al) / np.maximum(1 - al, 0.3), 0, 255)
        Image.fromarray(a.astype(np.uint8)).save(os.path.join(REF, n + ".png"))
        print("표시 지움:", n)


def cell_sample(rgb, fg, x0, y0, s, w, h, sy=None):
    """(x0, y0) 부터 s 픽셀 칸으로 w×h 픽셀을 뽑는다. 칸의 절반 이상이 그림이면 가장 흔한 색."""
    out = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    sy = s if sy is None else sy
    H, W = fg.shape
    for j in range(h):
        for i in range(w):
            ax, ay = int(round(x0 + i * s)), int(round(y0 + j * sy))
            bx, by = int(round(x0 + (i + 1) * s)), int(round(y0 + (j + 1) * sy))
            # 칸 가장자리는 이웃 칸과 섞여 있으니 가운데만 본다
            mx, my = max(1, (bx - ax) // 5), max(1, (by - ay) // 5)
            ax2, bx2, ay2, by2 = max(0, ax + mx), min(W, bx - mx), max(0, ay + my), min(H, by - my)
            if ax2 >= bx2 or ay2 >= by2:
                continue
            m = fg[ay2:by2, ax2:bx2]
            if m.mean() < 0.5:
                continue
            px = rgb[ay2:by2, ax2:bx2][m]
            # 마젠타와 섞인 가장자리 색은 빼고 고른다
            pink = (px[:, 0] - px[:, 1] > 50) & (px[:, 2] - px[:, 1] > 50)
            if (~pink).sum() > 0:
                px = px[~pink]
            if SAMPLE == "median":
                out.putpixel((i, j), tuple(int(v) for v in np.median(px, 0)) + (255,))
                continue
            q = (px // 12)
            keys = q[:, 0] * 10000 + q[:, 1] * 100 + q[:, 2]
            vals, counts = np.unique(keys, return_counts=True)
            top = vals[counts.argmax()]
            sel = px[keys == top].mean(0)
            out.putpixel((i, j), tuple(int(v) for v in sel) + (255,))
    return out


def area_sample(rgb, x0, y0, x1, y1, w, h):
    """배경처럼 꽉 찬 그림: 칸 평균으로 줄인 뒤 살짝 또렷하게."""
    im = Image.fromarray(rgb[int(y0):int(y1), int(x0):int(x1)].astype(np.uint8), "RGB")
    im = im.resize((w, h), Image.Resampling.BOX)
    im = ImageEnhance.Contrast(im).enhance(1.15)
    im = ImageEnhance.Sharpness(im).enhance(1.6)
    return im.convert("RGBA")


def runs(mask_cols, gap=6, min_w=40):
    out, x, W = [], 0, len(mask_cols)
    while x < W:
        if mask_cols[x]:
            s = x
            while x < W and (mask_cols[x] or mask_cols[x:x + gap].any()):
                x += 1
            if x - s > min_w:
                out.append((s, x))
        x += 1
    return out


def sprite_frames(rgb, fg, y0, y1, cols, scale, fw, fh, anchor_x):
    """한 줄의 프레임들을 같은 배율로 줄여 fw×fh 프레임으로 만든다.
    다리(아래쪽 1/4)의 가운데를 프레임의 anchor_x 에, 발끝을 맨 아래 줄에 맞춘다."""
    frames = []
    for (c0, c1) in cols:
        m = fg[y0:y1, c0:c1]
        ys = np.where(m.any(1))[0]
        top, bot = y0 + ys[0], y0 + ys[-1] + 1
        legs = fg[bot - (bot - top) // 4:bot, c0:c1]
        lx = np.where(legs.any(0))[0]
        leg_c = c0 + (lx[0] + lx[-1] + 1) / 2
        ox = leg_c - anchor_x * scale
        oy = bot - fh * scale
        frames.append(cell_sample(rgb, fg, ox, oy, scale, fw, fh))
    return frames


# ---------------------------------------------------------------- 팔레트 맞추기
def unify(images, colors=64):
    """모든 그림의 색을 모아 한 팔레트로 줄이고, 그 팔레트로 다시 칠한다."""
    px = []
    for im in images:
        a = np.asarray(im)
        px.append(a[a[..., 3] > 0][:, :3])
    allpx = np.concatenate(px)
    strip = Image.fromarray(allpx.reshape(1, -1, 3).astype(np.uint8), "RGB")
    pal_img = strip.quantize(colors=colors, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE)
    pal = np.array(pal_img.getpalette()[:colors * 3]).reshape(-1, 3)
    out = []
    for im in images:
        a = np.asarray(im).copy()
        m = a[..., 3] > 0
        c = a[m][:, :3].astype(np.int32)
        d = ((c[:, None, :] - pal[None, :, :]) ** 2).sum(2)
        a[m, :3] = pal[d.argmin(1)]
        out.append(Image.fromarray(a, "RGBA"))
    return out, pal


# ---------------------------------------------------------------- 시트 나누기
def foreground(a):
    return ndimage.binary_opening(~is_magenta(a), iterations=2)


def slot_frames(a, fg, row, slots, scale, fw, fh, anchor_x, foot_pad=0):
    """row=(y0,y1), slots=[(x0,x1),...] 각 칸에서 프레임 하나."""
    y0, y1 = row
    out = []
    for (x0, x1) in slots:
        sub = np.zeros_like(fg)
        sub[y0:y1, x0:x1] = fg[y0:y1, x0:x1]
        # 칸 안에서 가장 큰 덩어리 + 그 근처만 (옆 칸 그림이 넘어오는 것 방지)
        out.append(sprite_frames(a, sub, y0, y1, [(x0, x1)], scale, fw, fh, anchor_x)[0])
    return out


SURV_SLOTS = [(0, 240), (240, 480), (480, 720), (720, 960), (960, 1200), (1200, 1430),
              (1430, 1660), (1660, 1950), (1950, 2250), (2250, 2500), (2500, 2752)]
SURV_JOBS = ["cook", "mech", "medic", "gunner"]
SURV_TAGS = [("idle", [0, 1], 400), ("work", [3, 4, 5, 6], 160), ("shoot", [7, 8], 120), ("repair", [9, 10], 250)]
SURV_W, SURV_H, SURV_ANCHOR = 16, 16, 7


def convert_survivors():
    a = load("survivors.png")
    fg = foreground(a)
    rows = runs(fg.any(1), gap=10, min_w=100)
    sheets = {}
    for job, row in zip(SURV_JOBS, rows):
        # 서 있는 첫 프레임 키로 배율을 정한다
        m = fg[row[0]:row[1], SURV_SLOTS[0][0]:SURV_SLOTS[0][1]]
        ys = np.where(m.any(1))[0]
        scale = (ys[-1] - ys[0] + 1) / SURV_H
        frames = slot_frames(a, fg, row, SURV_SLOTS, scale, SURV_W, SURV_H, SURV_ANCHOR)
        sheets["survivor_" + job] = [(tag, [frames[i] for i in idx], ms) for tag, idx, ms in SURV_TAGS]
    return sheets


# 줄 순서, 프레임 크기, 다리 중심 x, 걷기/공격 칸 번호
ZOMBIE_ROWS = [
    ("zombie_normal", 20, 20, 7, [0, 1, 2, 3], [6, 7]),
    ("zombie_runner", 20, 20, 8, [0, 1, 2, 3], [1, 3]),
    ("zombie_screamer", 20, 20, 7, [1, 2, 3, 4], [6, 7]),
    ("zombie_brute", 28, 24, 10, [0, 1, 2, 3], [5, 6]),
    ("zombie_boss", 34, 30, 13, [0, 1, 2, 3], [5, 6]),
]


def convert_zombies():
    a = load("zombies.png")
    fg = foreground(a)
    rows = runs(fg.any(1), gap=10, min_w=100)
    sheets = {}
    for (name, fw, fh, ax, walk, atk), row in zip(ZOMBIE_ROWS, rows):
        cols = runs(fg[row[0]:row[1]].any(0), gap=12, min_w=60)
        c0, c1 = cols[walk[0]]
        m = fg[row[0]:row[1], c0:c1]
        ys = np.where(m.any(1))[0]
        scale = (ys[-1] - ys[0] + 1) / fh
        frames = slot_frames(a, fg, row, cols, scale, fw, fh, ax)
        sheets[name] = [("walk", [frames[i] for i in walk], 180), ("attack", [frames[i] for i in atk], 250)]
    return sheets


# 4×4 칸 (줄, 칸) -> 게임 매장. 남는 칸(옷가게2, 빈 매장, 어두운 극장, 사무실2)은 쓰지 않는다.
SHOP_TILES = {
    "shop_mart": (0, 0), "shop_hardware": (0, 1), "shop_pharmacy": (0, 2), "shop_clothing": (0, 3),
    "shop_sports": (1, 1), "shop_electro": (1, 2), "shop_foodcourt": (2, 0), "shop_cinema": (2, 1),
    "shop_office": (2, 3), "shop_security": (3, 1), "shop_closed": (3, 2), "shop_occupied": (3, 3),
}
SHOP_W, SHOP_H, SHOP_SIGN = 74, 32, 12
SIGN_Y = (0, 120)      # 칸 위쪽에서 간판 판 부분 (원본 픽셀)
ROOM_Y0 = 150          # 매장 안쪽 시작 (조명 아래)


def convert_shops():
    a = load("shops.png")
    fg = ~is_magenta(a)
    ys = runs(fg.mean(1) > 0.3, gap=4, min_w=100)
    xs = runs(fg.mean(0) > 0.3, gap=4, min_w=100)
    sheets = {}
    for name, (r, c) in SHOP_TILES.items():
        (y0, y1), (x0, x1) = ys[r], xs[c]
        top = area_sample(a, x0, y0 + SIGN_Y[0], x1, y0 + SIGN_Y[1], SHOP_W, SHOP_SIGN)
        room = area_sample(a, x0, y0 + ROOM_Y0, x1, y1, SHOP_W, SHOP_H - SHOP_SIGN)
        im = Image.new("RGBA", (SHOP_W, SHOP_H), (0, 0, 0, 0))
        im.paste(top, (0, 0))
        im.paste(room, (0, SHOP_SIGN))
        sheets[name] = im
    return sheets


# 배경: 제미나이 건물의 층과 계단을 게임 층(36줄)과 계단실(x 72)에 맞춘다. (원본 픽셀 기준)
BG_SCALE = 5.84                # 게임 1픽셀 = 원본 5.84픽셀
BG_ORIGIN = (1360, 500)        # 게임 (104, 50) 에 오는 원본 점: 매장 칸 왼쪽, 5층 천장
BG_BOARD_X = (175, 247)        # 옥상 광고판이 있는 게임 x 범위. 위가 잘리니 세로로 눌러서 넣는다
BG_BOARD_ROWS = (38, 50)       # 광고판 부분: 원래 50줄 -> 38줄


def convert_bg():
    a = load("bg.png")
    mag = is_magenta(a)
    ys = np.where((~mag).mean(1) > 0.5)[0]
    xs = np.where((~mag).mean(0) > 0.5)[0]
    a = a[ys[0] + 4:ys[-1] - 3, xs[0] + 4:xs[-1] - 3]
    ox, oy = BG_ORIGIN[0] - xs[0] - 4, BG_ORIGIN[1] - ys[0] - 4
    s = BG_SCALE
    extra = BG_BOARD_ROWS[1] - BG_BOARD_ROWS[0]
    # 게임 x 0..270, y -extra..240 범위를 원본에서 잘라 온다 (모자라면 가장자리 색으로 늘림)
    x0, y0 = ox - 104 * s, oy - (50 + extra) * s
    x1, y1 = ox + (270 - 104) * s, oy + (240 - 50) * s
    pad = int(max(0, -x0, -y0, x1 - a.shape[1], y1 - a.shape[0])) + 2
    a = np.pad(a, ((pad, pad), (pad, pad), (0, 0)), mode="edge")
    full = area_sample(a, x0 + pad, y0 + pad, x1 + pad, y1 + pad, 270, 240 + extra)
    out = full.crop((0, extra, 270, 240 + extra))
    bx0, bx1 = BG_BOARD_X
    board = full.crop((bx0, 0, bx1, BG_BOARD_ROWS[1])).resize((bx1 - bx0, BG_BOARD_ROWS[0]), Image.Resampling.NEAREST)
    out.paste(board, (bx0, 0))
    return out


# ---------------------------------------------------------------- 손보기
def _skin_rows(im):
    a = np.asarray(im).astype(int)
    skin = (a[..., 3] > 0) & (a[..., 0] > 190) & (a[..., 1] > 130) & (a[..., 2] < 150) & (a[..., 0] - a[..., 2] > 60)
    ys, xs = np.where(skin)
    return (ys.min(), (xs.min() + xs.max()) / 2) if len(ys) else (None, None)


def put_hat(src, dst):
    """제미나이가 요리사 사격 그림에서 모자를 빠뜨렸다. 서 있는 그림의 모자를 옮겨 씌운다."""
    k, cx = _skin_rows(src)
    k2, cx2 = _skin_rows(dst)
    if k is None or k2 is None:
        return dst
    dx, dy = int(round(cx2 - cx)), k2 - k
    out = dst.copy()
    for y in range(k):
        for x in range(src.width):
            p = src.getpixel((x, y))
            if p[3] and 0 <= x + dx < out.width and 0 <= y + dy < out.height:
                out.putpixel((x + dx, y + dy), p)
    return out


def shutter_lines(im):
    """닫힌 셔터: 줄이면서 사라진 가로 줄무늬를 다시 넣는다."""
    a = np.asarray(im).astype(np.float64).copy()
    for y in range(SHOP_SIGN + 1, SHOP_H - 2, 2):
        row = a[y, :, :3]
        bright = row.mean(1) > 70
        row[bright] *= 0.82
    return Image.fromarray(a.clip(0, 255).astype(np.uint8), "RGBA")


def dim(im, f):
    a = np.asarray(im).astype(np.float64).copy()
    a[..., :3] *= f
    return Image.fromarray(a.clip(0, 255).astype(np.uint8), "RGBA")


# ---------------------------------------------------------------- 실행
CHAR_COLORS, SCENE_COLORS = 36, 44   # 합쳐서 80색 (art/palette/deadmall.gpl)


def _flat(sheets):
    """{이름: [(태그, [그림], ms)] 또는 그림} -> 그림 목록과 되돌리는 함수"""
    imgs, slots = [], []
    for name, v in sheets.items():
        if isinstance(v, Image.Image):
            slots.append((name, None, None)); imgs.append(v)
        else:
            for ai, (_, fs, _) in enumerate(v):
                for fi in range(len(fs)):
                    slots.append((name, ai, fi)); imgs.append(fs[fi])
    return imgs, slots


def _unflat(sheets, imgs, slots):
    for im, (name, ai, fi) in zip(imgs, slots):
        if ai is None:
            sheets[name] = im
        else:
            sheets[name][ai][1][fi] = im


def build():
    chars = {}
    chars.update(convert_survivors())
    chars.update(convert_zombies())
    cook = chars["survivor_cook"]
    hat_src = cook[0][1][0]
    cook[2] = (cook[2][0], [put_hat(hat_src, f) for f in cook[2][1]], cook[2][2])

    scenes = dict(convert_shops())
    scenes["shop_closed"] = shutter_lines(scenes["shop_closed"])
    scenes["mall_bg"] = convert_bg()

    pal = []
    for group, n in ((chars, CHAR_COLORS), (scenes, SCENE_COLORS)):
        imgs, slots = _flat(group)
        imgs, p = unify(imgs, n)
        _unflat(group, imgs, slots)
        pal += [tuple(int(v) for v in c) for c in p]
    return chars, scenes, pal


def main():
    chars, scenes, pal = build()
    names = [f"캐릭터 {i + 1}" for i in range(CHAR_COLORS)] + [f"배경 {i + 1}" for i in range(SCENE_COLORS)]
    mp.PALETTE = [(n, "%02x%02x%02x" % c) for n, c in zip(names, pal)]
    mp.write_gpl(os.path.join(mp.ROOT, "palette", "deadmall.gpl"))
    for name, anims in chars.items():
        da.save(name, anims)
    for name, im in scenes.items():
        if name == "mall_bg":
            da.save(name, [(None, [im], 100)])
        elif name == "shop_closed":
            da.save(name, [(None, [im], 100)])
        elif name == "shop_occupied":
            da.save(name, [("idle", [im, dim(im, 0.8)], [900, 250])])
        else:
            da.save(name, [("open", [im, im], 500)])


if __name__ == "__main__":
    if len(sys.argv) > 2 and sys.argv[1] == "--clean":
        clean_watermark(sys.argv[2])
    else:
        main()
