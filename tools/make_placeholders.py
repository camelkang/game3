#!/usr/bin/env python3
"""데드몰 임시 도트 만들기.

지금 게임 화면의 임시 그림을 Aseprite 작업 파일과 내보내기 파일로 만든다.
- art/src/<이름>.aseprite : 크기, 프레임 수, 애니메이션 태그가 미리 잡힌 작업 파일.
  Aseprite에서 열고 그 위에 그리면 된다.
- art/export/<이름>.png, .json : Aseprite "스프라이트 시트 내보내기"와 같은 형식.
  게임(Godot)은 이 두 파일만 읽는다.
- art/palette/deadmall.gpl : 게임 팔레트. Aseprite 팔레트 메뉴에서 불러온다.

실제 그림으로 바꾼 파일은 이 스크립트가 덮어쓰지 않는다 (--force 를 줄 때만 덮어씀).
실행: python3 tools/make_placeholders.py   (Pillow 필요: pip install pillow)
"""
import json
import os
import struct
import sys
import zlib

from PIL import Image, ImageDraw

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "art")
FORCE = "--force" in sys.argv

# ---------------------------------------------------------------- 팔레트
PALETTE = [
    ("밤 하늘 1", "0f0e1a"), ("밤 하늘 2", "2b2340"), ("윤곽", "0d0c12"), ("그림자", "1a1418"),
    ("먼 건물", "1c1828"), ("계단실", "24212c"), ("바닥", "2a2230"), ("머리카락", "2a2433"),
    ("계단", "34303d"), ("벽", "3a3542"), ("간판 틀", "544c5e"), ("어두운 회색", "6c6577"),
    ("회색", "8a8296"), ("별", "c9c1d8"), ("흰색", "fff6e0"), ("달", "e9e2c8"),
    ("피부", "e8c39a"), ("피부 그림자", "b88a68"), ("램프", "f2b84b"), ("피", "d2402f"),
    ("주황 조끼", "d9603a"), ("주황", "d98a3a"), ("식량", "b8743c"), ("고철", "7d8a96"),
    ("약품", "4f9c88"), ("작업복", "5a8fc0"), ("하늘색", "7aa0c0"), ("나무", "9a7a4a"),
    ("일반 좀비 머리", "a7bf72"), ("일반 좀비 옷", "4f5a3a"), ("러너 머리", "c7d27a"), ("러너 옷", "6d7a3a"),
    ("덩치 머리", "93a866"), ("덩치 옷", "3e4a2c"), ("비명꾼 머리", "d8c0d8"), ("비명꾼 옷", "5a3a5a"),
    ("보스 옷", "6b3a3a"), ("신발", "3a3328"), ("셔터", "9aa0a8"), ("불꽃", "ffe9a0"),
]
C = {name: tuple(int(h[i:i + 2], 16) for i in (0, 2, 4)) + (255,) for name, h in PALETTE}
CLEAR = (0, 0, 0, 0)


def write_gpl(path):
    lines = ["GIMP Palette", "Name: DeadMall", "Columns: 8", "#"]
    for name, h in PALETTE:
        r, g, b = (int(h[i:i + 2], 16) for i in (0, 2, 4))
        lines.append(f"{r:3d} {g:3d} {b:3d}\t{name}")
    with open(path, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")


# ---------------------------------------------------------------- Aseprite 파일 쓰기
def _string(s):
    b = s.encode("utf-8")
    return struct.pack("<H", len(b)) + b


def _chunk(kind, data):
    return struct.pack("<IH", 6 + len(data), kind) + data


def write_aseprite(path, frames, tags, durations):
    """frames: 같은 크기의 RGBA 이미지 목록. tags: [(이름, 시작, 끝)]. 레이어 1개."""
    w, h = frames[0].size
    out = b""
    for i, img in enumerate(frames):
        chunks = []
        if i == 0:
            pal = struct.pack("<III8x", len(PALETTE), 0, len(PALETTE) - 1)
            for _, hx in PALETTE:
                pal += struct.pack("<H4B", 0, *(int(hx[k:k + 2], 16) for k in (0, 2, 4)), 255)
            chunks.append(_chunk(0x2019, pal))
            chunks.append(_chunk(0x2004, struct.pack("<HHHHHHB3x", 3, 0, 0, 0, 0, 0, 255) + _string("그림")))
            if tags:
                t = struct.pack("<H8x", len(tags))
                for name, a, b in tags:
                    t += struct.pack("<HHBH6x3BB", a, b, 0, 0, 0, 0, 0, 0) + _string(name)
                chunks.append(_chunk(0x2018, t))
        cel = struct.pack("<HhhBHh5x", 0, 0, 0, 255, 2, 0) + struct.pack("<HH", w, h)
        cel += zlib.compress(img.convert("RGBA").tobytes())
        chunks.append(_chunk(0x2005, cel))
        body = b"".join(chunks)
        out += struct.pack("<IHHH2xI", 16 + len(body), 0xF1FA, len(chunks), durations[i], len(chunks)) + body
    header = struct.pack("<IHHHHHIHII", 128 + len(out), 0xA5E0, len(frames), w, h, 32, 1, 100, 0, 0)
    header += struct.pack("<B3xHBBhhHH84x", 0, len(PALETTE), 1, 1, 0, 0, 16, 16)
    assert len(header) == 128
    with open(path, "wb") as f:
        f.write(header + out)


def write_export(name, frames, tags, durations):
    """Aseprite 의 가로 시트 + JSON(배열 형식) 내보내기와 같은 결과를 만든다."""
    w, h = frames[0].size
    sheet = Image.new("RGBA", (w * len(frames), h), CLEAR)
    meta_frames = []
    for i, img in enumerate(frames):
        sheet.paste(img, (i * w, 0))
        meta_frames.append({
            "filename": f"{name} {i}.aseprite",
            "frame": {"x": i * w, "y": 0, "w": w, "h": h},
            "rotated": False, "trimmed": False,
            "spriteSourceSize": {"x": 0, "y": 0, "w": w, "h": h},
            "sourceSize": {"w": w, "h": h},
            "duration": durations[i],
        })
    sheet.save(os.path.join(ROOT, "export", name + ".png"))
    data = {
        "frames": meta_frames,
        "meta": {
            "app": "https://www.aseprite.org/", "version": "1.3", "image": name + ".png",
            "format": "RGBA8888", "size": {"w": sheet.width, "h": h}, "scale": "1",
            "frameTags": [{"name": n, "from": a, "to": b, "direction": "forward", "color": "#000000ff"} for n, a, b in tags],
            "layers": [{"name": "그림", "opacity": 255, "blendMode": "normal"}], "slices": [],
        },
    }
    with open(os.path.join(ROOT, "export", name + ".json"), "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=1)


def save(name, anims):
    """anims: [(태그 이름, [프레임 이미지], 프레임 시간 ms)]. 태그 이름이 None 이면 태그 없음."""
    exp = os.path.join(ROOT, "export", name + ".png")
    marks = _marks()
    if not FORCE and os.path.exists(exp) and marks.get(name) != _sha(exp):
        print("건너뜀 (직접 그린 파일):", name)
        return
    frames, tags, durations = [], [], []
    for tag, imgs, ms in anims:
        if tag:
            tags.append((tag, len(frames), len(frames) + len(imgs) - 1))
        frames += imgs
        durations += [ms] * len(imgs)
    write_aseprite(os.path.join(ROOT, "src", name + ".aseprite"), frames, tags, durations)
    write_export(name, frames, tags, durations)
    marks[name] = _sha(exp)
    with open(_MARKS, "w", encoding="utf-8") as f:
        json.dump(marks, f, ensure_ascii=False, indent=1, sort_keys=True)
    print("만듦:", name, f"{frames[0].width}x{frames[0].height}", f"{len(frames)}프레임", [t[0] for t in tags])


# 이 스크립트가 만든 임시 그림의 지문. 내보내기 PNG 가 이것과 다르면 직접 그린 것으로 보고 건드리지 않는다.
_MARKS = os.path.join(ROOT, "src", "placeholders.json")


def _marks():
    if not os.path.exists(_MARKS):
        return {}
    with open(_MARKS, encoding="utf-8") as f:
        return json.load(f)


def _sha(path):
    import hashlib
    with open(path, "rb") as f:
        return hashlib.sha1(f.read()).hexdigest()


# ---------------------------------------------------------------- 그리기 도구
def canvas(w, h):
    img = Image.new("RGBA", (w, h), CLEAR)
    return img, ImageDraw.Draw(img)


def box(d, x, y, w, h, col):
    if w > 0 and h > 0:
        d.rectangle([x, y, x + w - 1, y + h - 1], fill=col)


# ---------------------------------------------------------------- 생존자 8x16
JOB_COLORS = {"cook": C["달"], "mech": C["작업복"], "medic": C["약품"], "gunner": C["주황 조끼"]}


def survivor_frame(job, pose, k):
    img, d = canvas(8, 16)
    body = JOB_COLORS[job]
    bob = 1 if pose == "idle" and k == 1 else 0
    box(d, 2, 1 + bob, 4, 4, C["피부"])                  # 머리
    box(d, 2, 1 + bob, 4, 1, C["머리카락"])              # 머리카락
    box(d, 1, 5 + bob, 6, 6 - bob, body)                 # 몸
    if job == "cook":
        box(d, 2, 7 + bob, 4, 4 - bob, C["흰색"])        # 앞치마
    step = pose == "work" and k % 2 == 1
    box(d, 2 if not step else 1, 11, 2, 4, C["머리카락"])  # 다리
    box(d, 4, 11, 2, 4, C["머리카락"])
    box(d, 1 if not step else 2, 15, 2, 1, C["신발"])
    box(d, 4, 15, 2, 1, C["신발"])
    if pose == "work":                                   # 물건 나르기: 팔이 오르내림
        ay = [7, 6, 7, 8][k]
        box(d, 0, ay, 1, 2, C["피부"])
        box(d, 7, ay, 1, 2, C["피부"])
        if k in (1, 2):
            box(d, 6, ay - 2, 2, 2, C["식량"])
    elif pose == "shoot":                                # 총을 왼쪽 위로
        box(d, 0, 6, 3, 1, C["윤곽"])
        box(d, 3, 7, 1, 1, C["피부"])
        if k == 1:
            box(d, 0, 5, 1, 1, C["불꽃"])
    elif pose == "repair":                               # 망치질
        hy = 5 if k == 0 else 8
        box(d, 7, hy, 1, 3, C["나무"])
        box(d, 6, hy, 2, 1, C["고철"])
        box(d, 6, 8, 1, 1, C["피부"])
    return img


def make_survivors():
    for job in JOB_COLORS:
        save("survivor_" + job, [
            ("idle", [survivor_frame(job, "idle", k) for k in range(2)], 400),
            ("work", [survivor_frame(job, "work", k) for k in range(4)], 150),
            ("shoot", [survivor_frame(job, "shoot", k) for k in range(2)], 120),
            ("repair", [survivor_frame(job, "repair", k) for k in range(2)], 200),
        ])


# ---------------------------------------------------------------- 좀비
ZOMBIES = {
    # 이름: (크기, 머리색, 옷색)
    "zombie_normal": ((8, 16), C["일반 좀비 머리"], C["일반 좀비 옷"]),
    "zombie_runner": ((8, 16), C["러너 머리"], C["러너 옷"]),
    "zombie_brute": ((12, 20), C["덩치 머리"], C["덩치 옷"]),
    "zombie_screamer": ((8, 16), C["비명꾼 머리"], C["비명꾼 옷"]),
    "zombie_boss": ((16, 24), C["일반 좀비 머리"], C["보스 옷"]),
}


def zombie_frame(name, pose, k):
    (w, h), head, cloth = ZOMBIES[name]
    img, d = canvas(w, h)
    s = w / 8.0
    bob = 1 if pose == "walk" and k % 2 == 1 else 0
    hw, bw = round(4 * s), round(6 * s)
    hx, bx = (w - hw) // 2, (w - bw) // 2
    leg_h = round(4 * s)
    body_h = round(6 * s)
    top = h - leg_h - body_h - hw
    box(d, hx, top + bob, hw, hw, head)
    box(d, hx, top + bob + hw // 2, 1, 1, C["피"])        # 눈
    box(d, bx, top + hw + bob, bw, body_h - bob, cloth)
    if name == "zombie_boss":
        box(d, bx + 2, top + hw + 2, bw - 4, 2, C["피"])
    lx = [0, 1, 0, -1][k] if pose == "walk" else 0
    box(d, bx + 1 + lx, h - leg_h, max(2, round(2 * s)), leg_h, C["신발"])
    box(d, bx + bw - 1 - max(2, round(2 * s)) - lx, h - leg_h, max(2, round(2 * s)), leg_h, C["신발"])
    arm_y = top + hw + 1 + bob
    reach = 2 if pose == "attack" and k == 1 else 1
    box(d, max(0, bx - reach), arm_y, reach + 1, max(1, round(s)), head)  # 앞으로 뻗은 팔
    if name == "zombie_screamer" and (pose == "attack" or k % 2 == 0):
        box(d, 0, max(0, top - 2), 3, 1, C["비명꾼 머리"])                 # 비명
    return img


def make_zombies():
    for name in ZOMBIES:
        save(name, [
            ("walk", [zombie_frame(name, "walk", k) for k in range(4)], 160),
            ("attack", [zombie_frame(name, "attack", k) for k in range(2)], 200),
        ])


# ---------------------------------------------------------------- 매장 74x32
SHOPS = {
    # id: (자원 색, 진열품 색 두 개)
    "mart": (C["식량"], C["램프"], C["피"]),
    "hardware": (C["고철"], C["나무"], C["회색"]),
    "pharmacy": (C["약품"], C["흰색"], C["피"]),
    "clothing": (C["고철"], C["비명꾼 옷"], C["작업복"]),
    "sports": (C["고철"], C["주황"], C["흰색"]),
    "electro": (C["약품"], C["윤곽"], C["하늘색"]),
    "foodcourt": (C["식량"], C["램프"], C["주황 조끼"]),
    "cinema": (C["고철"], C["피"], C["램프"]),
    "office": (C["약품"], C["회색"], C["흰색"]),
    "security": (C["고철"], C["작업복"], C["피"]),
}


def shop_frame(shop_id, k):
    wall, a, b = SHOPS[shop_id]
    img, d = canvas(74, 32)
    box(d, 0, 0, 74, 32, wall)
    box(d, 0, 0, 74, 12, tuple(int(v * 0.8) for v in wall[:3]) + (255,))   # 간판 자리 (이름은 게임이 씀)
    for row in range(2):                                                    # 진열대 두 줄
        y = 14 + row * 8
        box(d, 4, y + 5, 66, 1, C["나무"])
        for i in range(8):
            box(d, 6 + i * 8, y + 1, 4, 4, a if (i + row) % 2 == 0 else b)
    if k == 1:                                                              # 형광등 깜빡임
        box(d, 20, 12, 34, 1, C["흰색"])
    else:
        box(d, 20, 12, 34, 1, C["램프"])
    return img


def closed_frame():
    img, d = canvas(74, 32)
    box(d, 0, 0, 74, 32, (0x1d, 0x1b, 0x24, 255))
    for x in range(0, 74, 6):
        box(d, x, 4, 3, 28, C["계단실"])
    return img


def occupied_frame(k):
    img, d = canvas(74, 32)
    box(d, 0, 0, 74, 32, C["그림자"])
    for i in range(3):
        x = 10 + i * 20 + (1 if (k + i) % 2 else 0)
        box(d, x, 18, 6, 12, (0x3c, 0x4a, 0x30, 255))
        box(d, x + 1, 14, 4, 4, (0x4f, 0x5a, 0x3a, 255))
    return img


def make_shops():
    for sid in SHOPS:
        save("shop_" + sid, [("open", [shop_frame(sid, k) for k in range(2)], 600)])
    save("shop_closed", [(None, [closed_frame()], 100)])
    save("shop_occupied", [("idle", [occupied_frame(k) for k in range(2)], 500)])


# ---------------------------------------------------------------- 몰 배경 270x240
GROUND_Y, FLOOR_H, BUILDING_X, SLOT_W, STAIR_X = 230, 36, 104, 78, 72


def mall_bg():
    img, d = canvas(270, 240)
    for y in range(GROUND_Y):                                   # 하늘 그라데이션
        t = y / GROUND_Y
        col = tuple(round(C["밤 하늘 1"][i] * (1 - t) + C["밤 하늘 2"][i] * t) for i in range(3)) + (255,)
        box(d, 0, y, 270, 1, col)
    for i in range(40):
        box(d, (i * 53) % 270, (i * 29) % 40, 1, 1, C["별"] if i % 3 == 0 else (0x5b, 0x54, 0x70, 255))
    box(d, 190, 16, 9, 9, C["달"])
    box(d, 193, 16, 6, 6, (0xd6, 0xcf, 0xb2, 255))
    for i in range(5):
        hh = 40 + (i * 37 % 30)
        box(d, i * 14, GROUND_Y - hh, 12, hh, C["먼 건물"])
    box(d, 0, GROUND_Y, 270, 10, C["바닥"])
    top5 = GROUND_Y - 5 * FLOOR_H
    box(d, STAIR_X - 2, top5 - 14, BUILDING_X + SLOT_W * 2 - STAIR_X + 6, FLOOR_H * 5 + 14, C["벽"])
    box(d, STAIR_X, top5, 28, FLOOR_H * 5, C["계단실"])
    for n in range(1, 6):
        for k in range(6):
            box(d, STAIR_X + 2 + k * 4, GROUND_Y - (n - 1) * FLOOR_H - 6 - k * 5, 6, 2, C["계단"])
    box(d, BUILDING_X + 40, top5 - 14, 70, 3, C["간판 틀"])
    box(d, BUILDING_X + 120, top5 - 10, 24, 6, (0x2a, 0x27, 0x33, 255))
    return img


# ---------------------------------------------------------------- 방어선, 효과
def barricade_frame(k):
    """0: 멀쩡, 1: 금 감, 2: 부서짐, 3: 무너짐"""
    img, d = canvas(24, 10)
    if k < 3:
        for i in range(4 - k):
            box(d, 1 + i * 6, 2, 4, 8, C["나무"])
        box(d, 0, 3, 24, 2, (0x6b, 0x55, 0x33, 255))
        if k >= 1:
            box(d, 8, 2, 1, 3, C["윤곽"])
        if k == 2:
            box(d, 15, 6, 3, 1, C["윤곽"])
    else:
        box(d, 2, 8, 6, 2, C["나무"])
        box(d, 12, 9, 8, 1, C["나무"])
    return img


def shutter_frame():
    img, d = canvas(26, 14)
    for i in range(5):
        box(d, 0, i * 3, 26, 2, C["셔터"])
    return img


def fire_frame(k):
    img, d = canvas(24, 16)
    for i in range(6):
        hgt = 4 + ((i * 5 + k * 3) % 9)
        x = 1 + i * 4
        box(d, x, 16 - hgt, 3, hgt, C["주황 조끼"])
        box(d, x + 1, 16 - hgt + 2, 1, max(1, hgt - 4), C["불꽃"])
    return img


def heli_frame(k):
    img, d = canvas(40, 16)
    box(d, 4 if k == 0 else 0, 0, 36 if k == 0 else 40, 1, C["회색"])     # 회전 날개
    box(d, 19, 1, 2, 3, C["어두운 회색"])
    box(d, 8, 4, 22, 9, (0x4b, 0x5a, 0x3a, 255))
    box(d, 24, 5, 5, 4, C["하늘색"])
    box(d, 0, 6, 9, 2, (0x4b, 0x5a, 0x3a, 255))
    box(d, 8, 14, 24, 1, C["어두운 회색"])
    return img


def icon(kind):
    img, d = canvas(12, 12)
    if kind == "food":
        box(d, 2, 3, 8, 8, C["식량"]); box(d, 3, 1, 6, 2, C["흰색"]); box(d, 2, 6, 8, 1, C["피"])
    elif kind == "scrap":
        box(d, 1, 5, 10, 3, C["고철"]); box(d, 4, 2, 3, 9, C["회색"]); box(d, 5, 5, 1, 1, C["윤곽"])
    elif kind == "meds":
        box(d, 2, 2, 8, 8, C["흰색"]); box(d, 5, 3, 2, 6, C["피"]); box(d, 3, 5, 6, 2, C["피"])
    elif kind == "hope":
        box(d, 5, 1, 2, 10, C["램프"]); box(d, 1, 5, 10, 2, C["램프"]); box(d, 4, 4, 4, 4, C["흰색"])
    return img


def make_misc():
    save("mall_bg", [(None, [mall_bg()], 100)])
    save("barricade", [(None, [barricade_frame(k) for k in range(4)], 100)])
    save("shutter", [(None, [shutter_frame()], 100)])
    save("fx_fire", [("burn", [fire_frame(k) for k in range(6)], 80)])
    save("heli", [("fly", [heli_frame(k) for k in range(2)], 80)])
    for kind in ("food", "scrap", "meds", "hope"):
        save("icon_" + kind, [(None, [icon(kind)], 100)])


def main():
    for sub in ("src", "export", "palette"):
        os.makedirs(os.path.join(ROOT, sub), exist_ok=True)
    write_gpl(os.path.join(ROOT, "palette", "deadmall.gpl"))
    make_survivors()
    make_zombies()
    make_shops()
    make_misc()


if __name__ == "__main__":
    main()
