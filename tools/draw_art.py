#!/usr/bin/env python3
"""데드몰 도트 그림 (Claude 가 그린 1차 그림).

픽셀을 글자 지도로 적어 두고 Aseprite 작업 파일과 내보내기 파일을 만든다.
- 글자 하나 = 픽셀 하나. '.' 은 투명.
- 결과는 art/src/<이름>.aseprite, art/export/<이름>.png/.json (make_placeholders.py 와 같은 형식)
- 이 파일을 고쳐 다시 실행하거나, Aseprite 에서 작업 파일을 직접 고쳐 내보내도 된다.
  Aseprite 에서 고친 뒤에는 이 스크립트를 다시 돌리지 말 것 (덮어씀). 특정 그림만: draw_art.py survivor_cook

실행: python3 tools/draw_art.py   (Pillow 필요)
"""
import math
import os
import random
import sys

from PIL import Image, ImageDraw

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import make_placeholders as mp  # noqa: E402

# ---------------------------------------------------------------- 팔레트 (임시 팔레트 40색 + 음영)
EXTRA = [
    ("작업복 그림자", "3f6a96"), ("의무복 그림자", "357060"), ("조끼 그림자", "a8452a"), ("흰옷 그림자", "b9b2c6"),
    ("군복", "4b5a3a"), ("군복 그림자", "343f28"), ("바지", "3a3a52"), ("바지 그림자", "26263a"),
    ("상자", "b8743c"), ("상자 그림자", "8a5530"), ("총", "2b2b33"), ("총 하이라이트", "5c5c6a"),
    ("좀비 피부 그림자", "7d9354"), ("좀비 눈", "1d2414"), ("좀비 셔츠", "6b6f80"), ("좀비 셔츠 그림자", "4a4d5c"),
    ("러너 피부 그림자", "9aa65a"), ("러너 옷 그림자", "4f5a28"), ("덩치 피부 그림자", "6e8250"), ("덩치 셔츠", "8a7a5a"),
    ("덩치 셔츠 그림자", "625640"), ("비명꾼 피부 그림자", "a890a8"), ("비명꾼 머리카락", "3a2a40"), ("보스 피부", "b6c87a"),
    ("보스 피부 그림자", "84985a"), ("보스 앞치마", "c9c1b0"), ("보스 앞치마 그림자", "958e80"), ("진한 피", "8a2a22"),
    ("눈빛", "ffde59"), ("유리", "5a7a96"), ("유리 반사", "9bbad0"), ("벽돌", "4a3f4f"),
    ("벽돌 그림자", "332b38"), ("창문 불빛", "f6d77a"), ("도로", "1f1b26"), ("차선", "6c6577"),
    ("나무 그림자", "6b5433"), ("모래주머니", "a89a72"), ("모래주머니 그림자", "7a6e50"), ("불꽃 빨강", "b8321f"),
]
PALETTE = mp.PALETTE + EXTRA
mp.PALETTE = PALETTE
C = {name: tuple(int(h[i:i + 2], 16) for i in (0, 2, 4)) + (255,) for name, h in PALETTE}
CLEAR = (0, 0, 0, 0)


def shade(col, f):
    return tuple(max(0, min(255, round(v * f))) for v in col[:3]) + (255,)


def paint(img, rows, keys, ox=0, oy=0):
    """rows: 글자 지도. keys: 글자 -> 색. '.' 과 ' ' 은 건너뜀."""
    for y, row in enumerate(rows):
        for x, ch in enumerate(row):
            if ch in ". ":
                continue
            px, py = ox + x, oy + y
            if 0 <= px < img.width and 0 <= py < img.height:
                img.putpixel((px, py), keys[ch])
    return img


def blank(w, h):
    return Image.new("RGBA", (w, h), CLEAR)


def save(name, anims):
    frames, tags, durations = [], [], []
    for tag, imgs, ms in anims:
        if tag:
            tags.append((tag, len(frames), len(frames) + len(imgs) - 1))
        frames += imgs
        if isinstance(ms, list):
            durations += ms
        else:
            durations += [ms] * len(imgs)
    mp.write_aseprite(os.path.join(mp.ROOT, "src", name + ".aseprite"), frames, tags, durations)
    mp.write_export(name, frames, tags, durations)
    print("그림:", name, f"{frames[0].width}x{frames[0].height}", f"{len(frames)}프레임", [t[0] for t in tags])


# ================================================================ 생존자 8×16
# 정면에서 살짝 왼쪽을 보는 자세. 윗몸(0~10줄)과 다리(11~15줄)를 따로 적고 합친다.
SURV_HEAD = [
    "..hhhh..",
    ".hhhhhh.",
    ".hssssh.",
    ".sksskd.",
    ".ssssdd.",
    "..sddd..",
]
SURV_BODY = [
    ".cccccC.",
    "cccccccC",
    "cccccCCC",
    "scccccCs",
    ".cccccC.",
]
LEGS = {
    "stand": [".ppppP..", ".pp.PP..", ".pp.PP..", ".pp.PP..", ".bb.bb.."],
    "step1": [".ppppP..", ".pp..PP.", "pp...PP.", "pp....P.", "bb....bb"],
    "step2": [".ppppP..", "..pPP...", "..pPP...", "..pP....", "..bbb..."],
}
JOBS = {
    # 직업: (옷, 옷 그림자, 머리 위 덧그림, 몸 덧그림)
    "cook": ("흰색", "흰옷 그림자",
             ["..wwww..", ".wwwwww.", ".WwwwwW."],
             ["..rrrr..", "........", "...ww...", "........", "........"]),
    "mech": ("작업복", "작업복 그림자",
             ["..CCCC..", "CCCCCCC."],
             [".s....s.", "........", "........", "........", "...y...."]),
    "medic": ("약품", "의무복 그림자",
              [],
              ["........", "...r....", "..rrr...", "...r....", "........"]),
    "gunner": ("주황 조끼", "조끼 그림자",
               ["..GGGG..", ".GGGGGG."],
               [".gccccg.", "gcccccCg", "gcCcccCg", "scccccCs", ".gccccg."]),
}
SURV_KEYS = {
    "h": C["머리카락"], "s": C["피부"], "d": C["피부 그림자"], "k": C["윤곽"],
    "p": C["바지"], "P": C["바지 그림자"], "b": C["신발"],
    "w": C["흰색"], "W": C["흰옷 그림자"], "r": C["피"], "y": C["램프"],
    "G": C["군복"], "g": C["군복"], "x": C["상자"], "X": C["상자 그림자"],
    "n": C["나무"], "m": C["고철"], "f": C["불꽃"], "F": C["램프"],
    "u": C["총"], "U": C["총 하이라이트"],
}


def survivor(job, pose, k):
    cloth, cloth_dark, hat, over = JOBS[job]
    keys = dict(SURV_KEYS, c=C[cloth], C=C[cloth_dark])
    if job == "medic":
        keys["r"] = C["피"]
    img = blank(8, 16)
    bob = 0
    legs = "stand"
    if pose == "idle":
        bob = k
    elif pose == "work":
        bob = k % 2
        legs = ["stand", "step1", "stand", "step2"][k]
    elif pose == "repair":
        bob = 1 if k == 1 else 0
    upper = blank(8, 11)
    paint(upper, SURV_HEAD, keys)
    paint(upper, hat, keys)
    paint(upper, SURV_BODY, keys, 0, 6)
    paint(upper, over, keys, 0, 6)
    if pose == "work":                       # 상자를 안고 옮긴다
        paint(upper, ["..xxxx..", ".sxXXxs.", "..XXXX.."], keys, 0, 7)
    elif pose == "shoot":                    # 왼쪽 위로 총을 겨눈다
        paint(upper, ["UUuuus..", "...uu..."], keys, -1 + k, 7)
        if k == 1:
            paint(upper, ["f", "F"], keys, 0, 6)
    elif pose == "repair":                   # 망치질
        if k == 0:
            paint(upper, ["mm", ".n", ".n", ".n", ".s"], keys, 6, 4)
        else:
            paint(upper, ["......", "......", "..nnnm", "......s"], keys, 2, 7)
    img.alpha_composite(upper, (0, bob))
    paint(img, LEGS[legs], keys, 0, 11)
    if pose == "repair" and k == 1:
        paint(img, ["f.f"], keys, 5, 11)
    return img


def make_survivors():
    for job in JOBS:
        save("survivor_" + job, [
            ("idle", [survivor(job, "idle", k) for k in range(2)], 450),
            ("work", [survivor(job, "work", k) for k in range(4)], 160),
            ("shoot", [survivor(job, "shoot", k) for k in range(2)], [140, 70]),
            ("repair", [survivor(job, "repair", k) for k in range(2)], [260, 140]),
        ])


# ================================================================ 좀비
# 모두 왼쪽(바리케이드 쪽)을 보고 팔을 앞으로 뻗는다.
ZOMBIE_ART = {
    "zombie_normal": {
        "size": (8, 16),
        "keys": {"g": "일반 좀비 머리", "G": "좀비 피부 그림자", "k": "좀비 눈", "c": "좀비 셔츠", "C": "좀비 셔츠 그림자"},
        "upper": [
            "........",
            "..gggg..",
            ".gggggG.",
            ".kgkgGG.",
            ".gggggG.",
            ".gDDgG..",
            "..ccccC.",
            "ggccccCC",
            "GGcrcCCC",
            "..cCccC.",
            "..ccrcC.",
        ],
        "attack": [["gg......", "Ggcc....", "..cccc.."], ["........", "gggcc...", "GGcc...."]],
        "legs": [
            ["..pppP..", "..pp.P..", "..pp.P..", "..p..P..", "..bb.bb."],
            ["..pppP..", ".pp..P..", ".pp..PP.", ".p....P.", ".bb...bb"],
            ["..pppP..", "..pp.P..", "..pp.P..", "..p..P..", "..bb.bb."],
            ["..pppP..", "..ppP...", "..pPP...", "..pP....", "..bbb..."],
        ],
    },
    "zombie_runner": {
        "size": (8, 16),
        "keys": {"g": "러너 머리", "G": "러너 피부 그림자", "k": "좀비 눈", "c": "러너 옷", "C": "러너 옷 그림자"},
        "upper": [
            ".ggg....",
            "gggGG...",
            "kgkGG...",
            "gggG....",
            ".DgG....",
            "..ccC...",
            "gcccCC..",
            "G.cccC..",
            "...ccC..",
            "...rcC..",
            "...cC...",
        ],
        "attack": [["gg......", "Gccc...."], ["ggg.....", "G.cc...."]],
        "legs": [
            ["..pP....", ".pp.P...", "pp..PP..", "p....P..", "bb...bb."],
            ["..pP....", "..pPP...", "..ppP...", "..p.P...", ".bb.b..."],
            ["..pP....", ".pp.P...", ".p..PP..", "p....PP.", "b.....bb"],
            ["..pP....", "..pPP...", "..pP....", "..pP....", "..bb...."],
        ],
    },
    "zombie_screamer": {
        "size": (8, 16),
        "keys": {"g": "비명꾼 머리", "G": "비명꾼 피부 그림자", "k": "좀비 눈", "c": "비명꾼 옷", "C": "보스 옷",
                 "h": "비명꾼 머리카락"},
        "upper": [
            "..hhhh..",
            ".hgggghh",
            ".kgkgGhh",
            ".gDDgGh.",
            ".gDDgG.h",
            "..gDG...",
            "..cccC..",
            ".gccccC.",
            "g.ccrcC.",
            "..cccCC.",
            "..ccccC.",
        ],
        "attack": [["gg.cc...", "..cccc.."], ["g.......", "gg.cc..."]],
        "legs": [
            ["..cccC..", "..pp.P..", "..pp.P..", "..p..P..", "..bb.bb."],
            ["..cccC..", ".pp..P..", ".pp..PP.", ".p....P.", ".bb...bb"],
            ["..cccC..", "..pp.P..", "..pp.P..", "..p..P..", "..bb.bb."],
            ["..cccC..", "..ppP...", "..pPP...", "..pP....", "..bbb..."],
        ],
    },
    "zombie_brute": {
        "size": (12, 20),
        "keys": {"g": "덩치 머리", "G": "덩치 피부 그림자", "k": "좀비 눈", "c": "덩치 셔츠", "C": "덩치 셔츠 그림자"},
        "upper": [
            "............",
            "...gggg.....",
            "..ggggGG....",
            "..kgkgGG....",
            "..gggGGG....",
            "..gDDgG.....",
            ".ggggggGG...",
            "ggccccccCGG.",
            "Ggcccrcc CGG",
            "GGcccccccCGG",
            "..cccccccCG.",
            "..ccccrccCC.",
            "..cccccccCC.",
            "...ccccccC..",
        ],
        "attack": [["gggg........", "GGgccc......"], ["............", "ggggg.......", "GGGgcc......"]],
        "legs": [
            ["...pppppP..", "...ppp.PP..", "...ppp.PP..", "...pp..PP..", "...pp..PP..", "..bbb.bbb.."],
            ["...pppppP..", "..ppp..PP..", "..ppp..PPP.", "..pp....PP.", "..pp....PP.", ".bbb....bbb"],
            ["...pppppP..", "...ppp.PP..", "...ppp.PP..", "...pp..PP..", "...pp..PP..", "..bbb.bbb.."],
            ["...pppppP..", "...pppPP...", "...ppPPP...", "...ppPP....", "...ppPP....", "...bbbb...."],
        ],
    },
    "zombie_boss": {
        "size": (16, 24),
        "keys": {"g": "보스 피부", "G": "보스 피부 그림자", "k": "좀비 눈", "c": "보스 앞치마", "C": "보스 앞치마 그림자",
                 "e": "눈빛", "o": "보스 옷"},
        "upper": [
            "................",
            ".....gggg.......",
            "....ggggGG......",
            "...gggggGGG.....",
            "...egegggGG.....",
            "...gggggGGG.....",
            "...gDDDgGG......",
            "....gDggG.......",
            "..oooggooooo....",
            ".gooccccccoooG..",
            "gGoccccrcccoGGG.",
            "GGoccrRccccoGGG.",
            "G.occcrcccCoGGG.",
            "..occcccccCoGG..",
            "..occccrccCo....",
            "..occcccccCo....",
            "...ocCcccCCo....",
            "...oooooooo.....",
        ],
        "attack": [["gggg............", "GGgGoo.........."], ["................", "ggggg...........", "GGGgGoo........."]],
        "legs": [
            ["...pppp.PPP....", "...pppp.PPP....", "...ppp..PPP....", "...ppp..PPP....", "...ppp..PP.....", "..bbbb.bbbb...."],
            ["...pppp.PPP....", "..pppp...PPP...", "..ppp....PPP...", ".ppp......PP...", ".ppp......PP...", "bbbb.....bbbb.."],
            ["...pppp.PPP....", "...pppp.PPP....", "...ppp..PPP....", "...ppp..PPP....", "...ppp..PP.....", "..bbbb.bbbb...."],
            ["...pppp.PPP....", "....pppPPP.....", "....ppPPP......", "....ppPP.......", "....ppPP.......", "...bbbbb......."],
        ],
    },
}
ZOMBIE_COMMON = {"p": "바지", "P": "바지 그림자", "b": "신발", "D": "좀비 눈", "r": "피", "R": "진한 피"}


def zombie(name, pose, k):
    art = ZOMBIE_ART[name]
    w, h = art["size"]
    keys = {ch: C[n] for ch, n in ZOMBIE_COMMON.items()}
    keys.update({ch: C[n] for ch, n in art["keys"].items()})
    if name == "zombie_brute":
        keys["p"], keys["P"] = C["덩치 옷"], C["좀비 눈"]
    img = blank(w, h)
    legs = art["legs"][k % 4] if pose == "walk" else art["legs"][0]
    bob = 1 if pose == "walk" and k % 2 == 1 else 0
    upper = paint(blank(w, len(art["upper"])), [r.replace(" ", ".") for r in art["upper"]], keys)
    if pose == "attack":
        arm_row = 7 if h == 16 else (7 if h == 20 else 9)
        paint(upper, art["attack"][k], keys, 0, arm_row - 1)
    img.alpha_composite(upper, (0, bob))
    paint(img, legs, keys, 0, h - len(legs))
    return img


def make_zombies():
    for name in ZOMBIE_ART:
        save(name, [
            ("walk", [zombie(name, "walk", k) for k in range(4)], 170 if name != "zombie_runner" else 100),
            ("attack", [zombie(name, "attack", k) for k in range(2)], [220, 160]),
        ])


ONLY = [a for a in sys.argv[1:] if not a.startswith("-")]


def wanted(prefix):
    return not ONLY or any(o.startswith(prefix) or prefix.startswith(o) for o in ONLY)


def main():
    for sub in ("src", "export", "palette"):
        os.makedirs(os.path.join(mp.ROOT, sub), exist_ok=True)
    if not os.path.exists(os.path.join(mp.ROOT, "palette", "deadmall.gpl")):  # 2차 팔레트는 import_gemini.py 가 씀
        mp.write_gpl(os.path.join(mp.ROOT, "palette", "deadmall.gpl"))
    if wanted("survivor"):
        make_survivors()
    if wanted("zombie"):
        make_zombies()
    for fn, prefix in EXTRA_MAKERS:
        if wanted(prefix):
            fn()



# ================================================================ 그리기 도구 (사각형 기반)
class Pen:
    def __init__(self, img):
        self.img = img
        self.d = ImageDraw.Draw(img)

    def rect(self, x, y, w, h, col):
        if w > 0 and h > 0:
            self.d.rectangle([x, y, x + w - 1, y + h - 1], fill=col)

    def px(self, x, y, col):
        if 0 <= x < self.img.width and 0 <= y < self.img.height:
            self.img.putpixel((x, y), col)

    def hline(self, x, y, w, col):
        self.rect(x, y, w, 1, col)

    def vline(self, x, y, h, col):
        self.rect(x, y, 1, h, col)

    def frame(self, x, y, w, h, col):
        self.hline(x, y, w, col); self.hline(x, y + h - 1, w, col)
        self.vline(x, y, h, col); self.vline(x + w - 1, y, h, col)

    def dither(self, x, y, w, h, a, b, ratio):
        """ratio(0~1)만큼 b 를 섞은 체크무늬"""
        for j in range(h):
            for i in range(w):
                bayer = [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]][(y + j) % 4][(x + i) % 4] / 16
                col = b if bayer < ratio else a
                if col[3]:                                             # 투명은 건너뜀 (아래 그림 유지)
                    self.px(x + i, y + j, col)


# ================================================================ 매장 74×32
# 0~11줄: 간판 띠 (게임이 매장 이름을 씀), 12~28줄: 매장 안, 29~31줄: 바닥 타일
SHOP_WALL = {
    "mart": "5a3a2a", "hardware": "3d4450", "pharmacy": "2f5a52", "clothing": "4a3a50", "sports": "3a4a5a",
    "electro": "2a3a4a", "foodcourt": "5a4028", "cinema": "2a1e30", "office": "3a4048", "security": "28323a",
}


def shop_base(shop_id, k):
    img = blank(74, 32)
    p = Pen(img)
    wall = tuple(int(SHOP_WALL[shop_id][i:i + 2], 16) for i in (0, 2, 4)) + (255,)
    p.rect(0, 0, 74, 12, shade(wall, 0.45))                          # 간판 띠
    p.hline(0, 11, 74, shade(wall, 0.3))
    p.hline(0, 0, 74, shade(wall, 0.65))
    for x in (1, 72):
        p.vline(x, 1, 10, shade(wall, 0.6))
    p.rect(0, 12, 74, 17, wall)                                       # 뒷벽
    for y in range(12, 29):                                           # 위쪽이 밝은 조명 그라데이션
        p.hline(0, y, 74, shade(wall, 1.15 - (y - 12) * 0.02))
    lamp = C["흰색"] if k == 0 else C["램프"]
    p.hline(14, 12, 18, lamp); p.hline(42, 12, 18, lamp)              # 형광등
    p.hline(14, 13, 18, shade(wall, 1.4)); p.hline(42, 13, 18, shade(wall, 1.4))
    for x in range(0, 74, 6):                                         # 바닥 타일
        p.rect(x, 29, 5, 3, C["계단"] if (x // 6) % 2 else C["벽"])
    p.hline(0, 29, 74, C["간판 틀"])
    return img, p, wall


def shelf(p, x, y, w, items, wood=None):
    wood = wood or C["나무"]
    p.hline(x, y + 5, w, wood)
    p.hline(x, y + 6, w, C["나무 그림자"])
    for i in range(0, w - 2, 4):
        col = items[(i // 4 + y) % len(items)]
        hgt = 3 + ((i * 7 + y) % 2)
        p.rect(x + 1 + i, y + 5 - hgt, 3, hgt, col)
        p.px(x + 1 + i, y + 5 - hgt, shade(col, 1.35))


def draw_shop_detail(shop_id, p, k):
    W = C
    if shop_id == "mart":
        items = [W["피"], W["램프"], W["식량"], W["흰색"], W["약품"], W["작업복"]]
        shelf(p, 3, 15, 40, items); shelf(p, 3, 22, 40, items[::-1])
        p.rect(48, 14, 22, 15, W["유리"])                              # 냉장고
        p.frame(48, 14, 22, 15, W["고철"])
        p.vline(58, 14, 15, W["고철"])
        for i in range(3):
            p.rect(50 + i * 3, 17 + i * 4, 2, 3, W["흰색"]); p.rect(61 + i * 3, 18 + i * 3, 2, 3, W["피"])
        p.px(50 + k, 15, W["유리 반사"]); p.px(51 + k, 16, W["유리 반사"])
    elif shop_id == "hardware":
        p.rect(3, 14, 36, 13, W["나무 그림자"])                         # 공구 판
        for i in range(0, 34, 3):
            for j in range(0, 12, 3):
                p.px(4 + i, 15 + j, W["나무"])
        for i, (col, hgt) in enumerate([(W["고철"], 7), (W["피"], 5), (W["고철"], 8), (W["램프"], 6), (W["회색"], 7)]):
            p.vline(7 + i * 7, 16, hgt, W["나무"]); p.rect(6 + i * 7, 16, 3, 2, col)
        for i in range(4):                                             # 페인트 통
            p.rect(44 + i * 7, 22, 5, 6, [W["피"], W["작업복"], W["램프"], W["흰색"]][i])
            p.hline(44 + i * 7, 22, 5, W["고철"])
        for i in range(3):                                             # 기댄 판자
            p.rect(46 + i * 6, 14, 3, 8, W["나무"]); p.vline(48 + i * 6, 14, 8, W["나무 그림자"])
    elif shop_id == "pharmacy":
        items = [W["흰색"], W["약품"], W["피"], W["흰옷 그림자"], W["작업복"]]
        shelf(p, 3, 15, 34, items, W["흰옷 그림자"]); shelf(p, 3, 22, 34, items[::-1], W["흰옷 그림자"])
        p.rect(42, 21, 28, 8, W["흰색"]); p.hline(42, 21, 28, W["흰옷 그림자"])     # 계산대
        p.rect(52, 14, 7, 7, W["약품"] if k == 0 else shade(W["약품"], 1.3))       # 초록 십자 간판
        p.rect(54, 15, 3, 5, W["흰색"]); p.rect(53, 16, 5, 3, W["흰색"])
    elif shop_id == "clothing":
        for r, y in enumerate((14, 21)):                               # 옷걸이 두 줄
            p.hline(3, y, 40, W["고철"])
            for i in range(9):
                col = [W["피"], W["작업복"], W["램프"], W["흰색"], W["약품"], W["비명꾼 옷"]][(i + r * 2) % 6]
                p.rect(4 + i * 4, y + 1, 3, 5, col); p.vline(6 + i * 4, y + 1, 5, shade(col, 0.75))
        p.rect(52, 14, 4, 4, W["흰옷 그림자"])                         # 마네킹
        p.rect(50, 18, 8, 7, W["피"]); p.rect(51, 25, 2, 4, W["바지"]); p.rect(55, 25, 2, 4, W["바지"])
        p.rect(60, 15, 9, 12, W["유리"]); p.frame(60, 15, 9, 12, W["간판 틀"])     # 거울
        p.px(62 + k, 17, W["유리 반사"])
    elif shop_id == "sports":
        for i in range(5):                                             # 공 바구니
            p.rect(4 + i * 5, 22, 4, 4, [W["주황"], W["흰색"], W["주황"], W["램프"], W["흰색"]][i])
            p.px(5 + i * 5, 23, shade(W["흰색"], 1.0) if i % 2 == 0 else W["회색"])
        p.frame(3, 21, 26, 7, W["고철"])
        for i in range(4):                                             # 야구 방망이
            p.vline(34 + i * 3, 14, 12, W["나무"]); p.px(34 + i * 3, 14, W["나무 그림자"])
        p.rect(50, 20, 20, 3, W["윤곽"]); p.rect(50, 23, 3, 5, W["고철"]); p.rect(66, 18, 3, 10, W["고철"])  # 러닝머신
        p.rect(66, 16, 4, 3, W["유리"] if k == 0 else W["유리 반사"])
        p.rect(5, 14, 20, 5, W["작업복"]); p.hline(5, 16, 20, W["흰색"])  # 현수막
    elif shop_id == "electro":
        for i in range(3):                                             # 벽걸이 TV
            x = 4 + i * 15
            p.rect(x, 14, 13, 8, W["윤곽"])
            screen = [W["유리 반사"], W["작업복"], W["약품"]][(i + k) % 3]
            p.rect(x + 1, 15, 11, 6, screen); p.hline(x + 1, 15, 11, shade(screen, 1.25))
        for i in range(3):                                             # 세탁기
            x = 4 + i * 12
            p.rect(x, 23, 10, 6, W["흰색"]); p.hline(x, 23, 10, W["흰옷 그림자"])
            p.rect(x + 3, 24, 4, 4, W["유리"]); p.px(x + 4, 25, W["유리 반사"])
        p.rect(52, 15, 18, 14, W["흰옷 그림자"]); p.vline(61, 15, 14, W["회색"])    # 냉장고
        p.px(59, 20, W["고철"]); p.px(63, 20, W["고철"])
    elif shop_id == "foodcourt":
        p.rect(3, 14, 30, 6, W["윤곽"])                                # 메뉴판
        for i in range(3):
            p.rect(5 + i * 10, 15, 8, 4, [W["램프"], W["주황"], W["피"]][(i + k) % 3])
        p.rect(3, 22, 30, 7, W["나무"]); p.hline(3, 22, 30, W["주황"])    # 주문대
        for i in range(3):                                             # 테이블
            x = 40 + i * 11
            p.rect(x, 22, 8, 2, W["흰색"]); p.vline(x + 3, 24, 5, W["고철"])
            p.rect(x + 2, 21, 3, 1, [W["피"], W["램프"], W["식량"]][i])
            p.rect(x - 1, 25, 2, 4, W["주황"]); p.rect(x + 7, 25, 2, 4, W["주황"])
    elif shop_id == "cinema":
        p.rect(3, 14, 42, 12, shade(W["유리 반사"], 0.5 if k == 0 else 0.6))   # 스크린 빛
        p.rect(4, 15, 40, 10, shade(W["유리 반사"], 0.8 if k == 0 else 0.95))
        for i in range(10):                                            # 좌석 뒷모습
            p.rect(3 + i * 4, 25, 3, 4, W["피"]); p.px(3 + i * 4, 25, shade(W["피"], 1.3))
        p.rect(50, 14, 8, 11, W["램프"]); p.rect(51, 15, 6, 9, W["피"])    # 포스터
        p.rect(61, 14, 8, 11, W["작업복"]); p.rect(62, 15, 6, 9, W["윤곽"])
        p.rect(52, 25, 14, 4, W["흰색"])                                # 팝콘 기계
        for i in range(4):
            p.px(54 + i * 3, 26 + (i + k) % 2, W["램프"])
    elif shop_id == "office":
        for i in range(3):                                             # 책상과 모니터
            x = 3 + i * 16
            p.rect(x, 22, 14, 2, W["나무"]); p.vline(x + 1, 24, 5, W["나무 그림자"]); p.vline(x + 12, 24, 5, W["나무 그림자"])
            p.rect(x + 3, 16, 8, 6, W["윤곽"]); p.rect(x + 4, 17, 6, 4, W["유리 반사"] if (i + k) % 2 else W["작업복"])
            p.vline(x + 7, 21, 1, W["고철"])
        p.rect(54, 14, 8, 15, W["고철"])                                # 서류함
        for j in range(3):
            p.hline(55, 17 + j * 4, 6, W["회색"]); p.px(58, 18 + j * 4, W["흰색"])
        p.rect(64, 17, 6, 12, W["흰색"]); p.rect(65, 13, 4, 4, W["유리"])   # 정수기
    elif shop_id == "security":
        for i in range(4):                                             # CCTV 화면 벽
            for j in range(2):
                x, y = 3 + i * 10, 14 + j * 6
                p.rect(x, y, 9, 5, W["윤곽"])
                on = (i + j + k) % 4 != 0
                p.rect(x + 1, y + 1, 7, 3, shade(W["약품"], 1.3) if on else shade(W["약품"], 0.5))
                if on:
                    p.px(x + 2 + (i * 3 + k) % 5, y + 2, W["흰색"])
        p.rect(3, 26, 38, 3, W["고철"])                                 # 콘솔
        p.px(8, 26, W["피"]); p.px(12, 26, W["약품"]); p.px(16, 26, W["램프"] if k else W["피"])
        for i in range(3):                                             # 사물함
            p.rect(48 + i * 7, 14, 6, 15, W["작업복 그림자"]); p.vline(48 + i * 7, 14, 15, W["작업복"])
            p.px(52 + i * 7, 20, W["고철"])


def shop_open(shop_id, k):
    img, p, wall = shop_base(shop_id, k)
    draw_shop_detail(shop_id, p, k)
    return img


def shop_closed():
    img = blank(74, 32)
    p = Pen(img)
    p.rect(0, 0, 74, 12, (0x1d, 0x1b, 0x24, 255))
    p.hline(0, 11, 74, C["윤곽"])
    p.rect(0, 12, 74, 20, C["셔터"])                                  # 내려간 셔터
    for y in range(12, 31, 2):
        p.hline(0, y, 74, shade(C["셔터"], 0.72))
    p.dither(0, 12, 74, 19, C["셔터"], shade(C["셔터"], 0.8), 0.15)
    for y in range(12, 31, 2):
        p.hline(0, y, 74, shade(C["셔터"], 0.7))
    p.hline(0, 30, 74, C["고철"]); p.hline(0, 31, 74, C["윤곽"])
    p.rect(34, 27, 6, 3, C["고철"]); p.rect(36, 25, 2, 2, C["고철"])    # 손잡이와 자물쇠
    p.rect(42, 27, 3, 3, C["램프"]); p.px(43, 28, C["윤곽"])
    p.vline(0, 12, 20, C["간판 틀"]); p.vline(73, 12, 20, C["간판 틀"])
    return img


def shop_occupied(k):
    img = blank(74, 32)
    p = Pen(img)
    p.rect(0, 0, 74, 12, (0x1a, 0x12, 0x16, 255))
    p.rect(0, 12, 74, 20, (0x1e, 0x16, 0x1a, 255))
    p.dither(0, 12, 74, 17, (0x1e, 0x16, 0x1a, 255), (0x2a, 0x1c, 0x22, 255), 0.25)
    if k == 0:                                                         # 비상등
        p.rect(34, 12, 6, 2, C["피"])
        p.dither(26, 14, 22, 6, (0x1e, 0x16, 0x1a, 255), (0x4a, 0x1e, 0x20, 255), 0.4)
    else:
        p.rect(34, 12, 6, 2, C["진한 피"])
    for i, (x, y) in enumerate([(4, 18), (24, 20), (50, 17)]):           # 쓰러진 진열대
        p.rect(x, y + 6, 14, 2, C["나무 그림자"]); p.rect(x + 2, y + 4, 10, 2, shade(C["나무"], 0.6))
    p.px(18, 27, C["진한 피"]); p.px(19, 27, C["진한 피"]); p.px(57, 26, C["진한 피"])
    zkeys = {"g": shade(C["일반 좀비 머리"], 0.55), "c": shade(C["좀비 셔츠"], 0.55), "p": shade(C["바지"], 0.7),
             "k": C["피"]}
    zmap = ["..gg..", ".gkgk.", ".gggg.", "gcccc.", "gcccc.", ".cccc.", ".p..p.", ".p..p.", ".p..p."]
    for i, x in enumerate((12, 38, 60)):
        bob = (k + i) % 2
        paint(img, zmap, zkeys, x + bob, 20 + bob)
    return img


# ================================================================ 몰 배경 270×240
GROUND_Y, FLOOR_H, BUILDING_X, SLOT_W, STAIR_X = 230, 36, 104, 78, 72


def mall_bg():
    img = blank(270, 240)
    p = Pen(img)
    sky1, sky2 = C["밤 하늘 1"], C["밤 하늘 2"]
    for y in range(GROUND_Y):                                          # 하늘: 4단 그라데이션 + 디더
        t = y / GROUND_Y
        band = min(3, int(t * 4))
        a = tuple(round(sky1[i] + (sky2[i] - sky1[i]) * band / 4) for i in range(3)) + (255,)
        b = tuple(round(sky1[i] + (sky2[i] - sky1[i]) * (band + 1) / 4) for i in range(3)) + (255,)
        p.dither(0, y, 270, 1, a, b, (t * 4) - band)
    rnd = random.Random(7)
    for i in range(70):                                                # 별
        x, y = rnd.randrange(270), rnd.randrange(110)
        p.px(x, y, C["별"] if rnd.random() < 0.3 else (0x5b, 0x54, 0x70, 255))
    for (x, y) in [(30, 20), (240, 12), (150, 30)]:
        p.px(x, y, C["흰색"]); p.px(x - 1, y, C["별"]); p.px(x + 1, y, C["별"]); p.px(x, y - 1, C["별"]); p.px(x, y + 1, C["별"])
    # 달
    for y in range(-6, 7):
        for x in range(-6, 7):
            if x * x + y * y <= 36:
                p.px(196 + x, 22 + y, C["달"] if x + y < 4 else (0xd6, 0xcf, 0xb2, 255))
    for (x, y) in [(194, 20), (198, 25), (199, 19)]:
        p.px(x, y, (0xc8, 0xc0, 0xa0, 255))
    # 구름 띠
    for (x, y, w) in [(10, 40, 50), (150, 50, 70), (220, 38, 40)]:
        p.dither(x, y, w, 3, (0, 0, 0, 0), (0x3a, 0x33, 0x52, 255), 0.35)
    # 먼 도시 실루엣
    for i, (x, w, h) in enumerate([(0, 16, 70), (14, 12, 52), (24, 18, 88), (40, 14, 60), (52, 16, 76),
                                   (200, 20, 40), (248, 22, 30)]):
        p.rect(x, GROUND_Y - h, w, h, C["먼 건물"])
        p.hline(x, GROUND_Y - h, w, shade(C["먼 건물"], 1.3))
        for wy in range(GROUND_Y - h + 4, GROUND_Y - 4, 6):
            for wx in range(x + 2, x + w - 2, 4):
                if rnd.random() < 0.18:
                    p.rect(wx, wy, 2, 2, C["창문 불빛"] if rnd.random() < 0.6 else (0x8a, 0x7a, 0x50, 255))
    p.vline(33, GROUND_Y - 98, 10, C["먼 건물"]); p.px(33, GROUND_Y - 99, C["피"])   # 안테나 불빛
    # 땅: 인도와 도로
    p.rect(0, GROUND_Y, 270, 10, C["도로"])
    p.hline(0, GROUND_Y, 270, C["바닥"]); p.hline(0, GROUND_Y + 1, 270, shade(C["바닥"], 1.2))
    for x in range(0, 270, 12):
        p.hline(x, GROUND_Y + 6, 6, C["차선"])
    # 버려진 차 (왼쪽 아래)
    p.rect(6, GROUND_Y - 9, 26, 6, (0x6b, 0x3a, 0x3a, 255)); p.rect(11, GROUND_Y - 13, 14, 4, (0x6b, 0x3a, 0x3a, 255))
    p.rect(13, GROUND_Y - 12, 4, 3, C["유리"]); p.rect(19, GROUND_Y - 12, 5, 3, C["유리"])
    p.rect(9, GROUND_Y - 3, 5, 3, C["윤곽"]); p.rect(24, GROUND_Y - 3, 5, 3, C["윤곽"])
    p.px(6, GROUND_Y - 8, C["램프"])
    # 가로등
    p.vline(60, GROUND_Y - 34, 34, C["간판 틀"]); p.hline(60, GROUND_Y - 34, 5, C["간판 틀"])
    p.rect(63, GROUND_Y - 33, 3, 2, C["창문 불빛"])
    p.dither(58, GROUND_Y - 31, 12, 31, (0, 0, 0, 0), (0x3a, 0x34, 0x3a, 255), 0.25)
    # 몰 건물
    top5 = GROUND_Y - 5 * FLOOR_H
    bx0, bx1 = STAIR_X - 2, BUILDING_X + SLOT_W * 2 + 4
    p.rect(bx0, top5 - 14, bx1 - bx0, FLOOR_H * 5 + 14, C["벽"])
    for y in range(top5 - 14, GROUND_Y, 4):                             # 외벽 패널 줄눈
        p.hline(bx0, y, bx1 - bx0, C["벽돌"])
    p.hline(bx0 - 1, top5 - 15, bx1 - bx0 + 2, C["간판 틀"])               # 옥상 난간
    for x in range(bx0, bx1, 5):
        p.vline(x, top5 - 19, 4, C["간판 틀"])
    p.hline(bx0, top5 - 19, bx1 - bx0, C["간판 틀"])
    # 간판 (글자는 게임이 씀)
    p.rect(BUILDING_X + 38, top5 - 13, 74, 11, C["윤곽"])
    p.frame(BUILDING_X + 38, top5 - 13, 74, 11, C["간판 틀"])
    for x in range(BUILDING_X + 40, BUILDING_X + 110, 4):
        p.px(x, top5 - 12, C["램프"] if (x // 4) % 3 else C["피"])
    # 헬리포트
    p.rect(BUILDING_X + 118, top5 - 12, 28, 8, (0x2a, 0x27, 0x33, 255))
    p.frame(BUILDING_X + 118, top5 - 12, 28, 8, C["램프"])
    # 층 사이 콘크리트 슬래브와 매장 칸 틀
    for n in range(0, 6):
        y = GROUND_Y - n * FLOOR_H
        p.rect(BUILDING_X - 2, y - 2, SLOT_W * 2 + 4, 2, C["간판 틀"]) if n else None
        p.hline(BUILDING_X - 2, y, SLOT_W * 2 + 4, C["벽돌 그림자"])
    for n in range(1, 6):
        y = GROUND_Y - n * FLOOR_H
        for k in range(2):
            p.frame(BUILDING_X + k * SLOT_W + 1, y + 1, SLOT_W - 2, FLOOR_H - 2, C["벽돌 그림자"])
    # 계단실
    p.rect(STAIR_X, top5, 28, FLOOR_H * 5, C["계단실"])
    p.vline(STAIR_X, top5, FLOOR_H * 5, C["윤곽"]); p.vline(STAIR_X + 27, top5, FLOOR_H * 5, C["윤곽"])
    for n in range(1, 6):
        base = GROUND_Y - (n - 1) * FLOOR_H
        for k in range(6):                                              # 계단 디딤판
            x, y = STAIR_X + 2 + k * 4, base - 6 - k * 5
            p.rect(x, y, 6, 2, C["계단"]); p.hline(x, y, 6, shade(C["계단"], 1.35))
        for k in range(6):                                              # 난간
            p.px(STAIR_X + 4 + k * 4, base - 11 - k * 5, C["고철"])
            p.px(STAIR_X + 5 + k * 4, base - 11 - k * 5, C["고철"])
        p.hline(STAIR_X, base - 1, 28, C["윤곽"])
        p.rect(STAIR_X + 20, base - FLOOR_H + 4, 5, 3, C["약품"])           # 비상구 표시
        p.px(STAIR_X + 21, base - FLOOR_H + 5, C["흰색"])
    # 1층 입구 유리문
    p.rect(BUILDING_X + SLOT_W * 2 + 1, GROUND_Y - 20, 3, 20, C["유리"])
    return img


# ================================================================ 방어선과 효과
def barricade(k):
    """0 멀쩡, 1 금 감, 2 부서짐, 3 무너짐"""
    img = blank(24, 10)
    p = Pen(img)
    if k < 3:
        bags = [(0, 6), (6, 6), (12, 6), (18, 6), (3, 3), (9, 3), (15, 3)]
        for i, (x, y) in enumerate(bags):                                # 모래주머니
            if k >= 1 and i in (4, 6) or k == 2 and i in (5, 1):
                continue
            p.rect(x, y, 6, 4, C["모래주머니"]); p.hline(x, y + 3, 6, C["모래주머니 그림자"])
            p.vline(x + 5, y, 4, C["모래주머니 그림자"]); p.px(x + 2, y + 1, shade(C["모래주머니"], 1.15))
        planks = [(0, 1, 24), (2, 4, 20)] if k == 0 else ([(1, 2, 14)] if k == 1 else [])
        for (x, y, w) in planks:                                         # 가로 판자
            p.rect(x, y, w, 2, C["나무"]); p.hline(x, y + 1, w, C["나무 그림자"])
            p.px(x + 1, y, C["고철"]); p.px(x + w - 2, y, C["고철"])
        if k >= 1:
            p.px(9, 7, C["윤곽"]); p.px(10, 8, C["윤곽"])
        if k == 2:
            p.px(16, 8, C["윤곽"]); p.px(3, 9, C["모래주머니"]); p.px(22, 9, C["모래주머니"])
    else:
        for (x, y) in [(1, 7), (8, 8), (15, 7)]:
            p.rect(x, y, 6, 3, C["모래주머니 그림자"]); p.hline(x, y, 6, C["모래주머니"])
        p.rect(4, 6, 9, 1, C["나무 그림자"]); p.px(20, 9, C["나무"])
    return img


def shutter_art():
    img = blank(26, 14)
    p = Pen(img)
    p.rect(0, 0, 26, 14, C["셔터"])
    for y in range(0, 14, 2):
        p.hline(0, y + 1, 26, shade(C["셔터"], 0.7))
    p.hline(0, 0, 26, C["흰색"]); p.hline(0, 13, 26, C["윤곽"])
    p.vline(0, 0, 14, C["간판 틀"]); p.vline(25, 0, 14, C["간판 틀"])
    p.rect(11, 10, 4, 2, C["고철"])
    return img


def fire(k):
    img = blank(24, 16)
    for x in range(24):
        h = 5 + 6 * (0.5 + 0.5 * math.sin(x * 0.9 + k * 1.3)) + 3 * (0.5 + 0.5 * math.sin(x * 2.3 - k * 2.1))
        h = int(min(15, h))
        for j in range(h):
            y = 15 - j
            t = j / max(1, h)
            if t > 0.85 and (x + k) % 2:
                continue
            col = C["불꽃 빨강"] if t > 0.7 else C["주황 조끼"] if t > 0.4 else C["램프"] if t > 0.15 else C["불꽃"]
            if abs(x - 12) > 9 and t > 0.5:
                continue
            img.putpixel((x, y), col)
    p = Pen(img)
    for (x, y) in [(4, 3), (13, 1), (19, 4)]:                               # 불똥
        p.px(x + (k % 3) - 1, y + (k % 2), C["램프"])
    return img


def heli(k):
    img = blank(40, 16)
    p = Pen(img)
    body, dark = (0x4b, 0x5a, 0x3a, 255), (0x34, 0x3f, 0x28, 255)
    if k == 0:                                                         # 회전 날개
        p.hline(2, 0, 36, C["회색"]); p.hline(0, 1, 6, C["어두운 회색"]); p.hline(34, 1, 6, C["어두운 회색"])
    else:
        p.hline(12, 0, 16, C["회색"]); p.dither(0, 0, 40, 1, (0, 0, 0, 0), C["어두운 회색"], 0.35)
    p.vline(19, 1, 3, C["어두운 회색"])
    p.rect(10, 4, 20, 8, body)                                          # 몸통
    p.hline(10, 11, 20, dark); p.hline(11, 4, 18, shade(body, 1.25))
    p.rect(24, 5, 6, 5, C["유리"]); p.rect(25, 5, 3, 2, C["유리 반사"])        # 조종석
    p.rect(30, 7, 2, 4, body)
    p.rect(0, 6, 11, 2, body); p.hline(0, 7, 11, dark)                    # 꼬리
    p.rect(0, 3, 2, 4, body)
    p.px(1, 2 + k, C["회색"])                                             # 꼬리 날개
    p.rect(13, 6, 6, 3, dark); p.px(15, 7, C["램프"])                       # 문과 표시등
    p.hline(10, 14, 22, C["어두운 회색"]); p.vline(14, 12, 2, C["어두운 회색"]); p.vline(26, 12, 2, C["어두운 회색"])
    p.px(31, 9, C["피"] if k == 0 else C["진한 피"])
    return img


ICONS = {
    "food": ["....ww......", "...wwww.....", "..xxxxxx....", ".xXrrrrXx...", ".xXrwwrXx...", ".xXrrrrXx...",
             ".xXxxxxXx...", ".xXxxxxXx...", ".xXxxxxXx...", "..XXXXXX....", "............", "............"],
    "scrap": ["............", "....mm......", "...mMMm.....", "..mMMMMm.mm.", ".mMMkkMMmMm.", ".mMMkkMMMm..",
              "..mMMMMm....", "...mMMm.....", "....mm......", "......nnn...", ".....nnn....", "............"],
    "meds": ["............", ".wwwwwwwww..", ".wWWWWWWWw..", ".wWWrrWWWw..", ".wWrrrrWWw..", ".wWrrrrWWw..",
             ".wWWrrWWWw..", ".wWWWWWWWw..", ".wwwwwwwww..", "..WWWWWWW...", "............", "............"],
    "hope": [".....y......", ".....y......", "....yfy.....", ".y.yfffy.y..", "..yffwffy...", "yyffwwwffyy.",
             "..yffwffy...", ".y.yfffy.y..", "....yfy.....", ".....y......", ".....y......", "............"],
}
ICON_KEYS = {"w": C["흰색"], "W": C["흰옷 그림자"], "x": C["식량"], "X": C["상자 그림자"], "r": C["피"],
             "m": C["회색"], "M": C["고철"], "k": C["윤곽"], "n": C["나무"], "y": C["램프"], "f": C["불꽃"]}


def make_shops():
    for sid in SHOP_WALL:
        save("shop_" + sid, [("open", [shop_open(sid, k) for k in range(2)], [1800, 120])])
    save("shop_closed", [(None, [shop_closed()], 100)])
    save("shop_occupied", [("idle", [shop_occupied(k) for k in range(2)], [500, 300])])


def make_misc():
    save("mall_bg", [(None, [mall_bg()], 100)])
    save("barricade", [(None, [barricade(k) for k in range(4)], 100)])
    save("shutter", [(None, [shutter_art()], 100)])
    save("fx_fire", [("burn", [fire(k) for k in range(6)], 70)])
    save("heli", [("fly", [heli(k) for k in range(2)], 60)])
    for kind, rows in ICONS.items():
        save("icon_" + kind, [(None, [paint(blank(12, 12), rows, ICON_KEYS)], 100)])


EXTRA_MAKERS = [(make_shops, "shop"), (make_misc, "misc")]

if __name__ == "__main__":
    main()
