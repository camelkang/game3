extends Control
## 지금 방어 중인 층의 복도를 옆에서 본 모습으로 그린다 (횡스크롤).
## 왼쪽부터 아래층 계단, 매장 두 칸, 사수와 수리 담당, 바리케이드, 좀비가 내려오는 오른쪽 에스컬레이터.
## 세계 좌표 WORLD_W×VIEW_H 를 ZOOM 배로 키워 그리고, 화면에는 가로 VIEW_W 만큼 보인다. 손가락으로 끌어 좌우로 본다.
## res://art/export 에 Aseprite 내보내기 파일이 있으면 그 스프라이트로 그리고, 없으면 사각형으로 그린다.
## 파일 이름과 크기는 art/README.md 참고.

const ZOOM := 3.0
const VIEW_W := 180.0
const VIEW_H := 96.0
const WORLD_W := 392.0
const FLOOR_Y := 62.0           # 벽과 바닥의 경계
const FEET_Y := 86.0           # 사람 발끝 (가운데 줄)
const SHOP_Y := 30.0            # 매장 그림 윗줄
const SHOP_XS := [30.0, 108.0]  # 매장 두 칸의 왼쪽 x
const GUN_X := 172.0            # 사수 자리 시작
const BAR_X := 224.0            # 바리케이드 왼쪽 x (그림 32×22)
const PATH_X := 256.0           # 좀비 길 시작 (문 앞)
const PATH_SCALE := 0.38        # 게임 거리 1 = 세계 0.38픽셀 (문까지 300 -> 114픽셀)
const ESC_X := 372.0            # 에스컬레이터
const DEFAULT_CAM := 166.0

const BG_BOARD := Vector2(180, 15)   # mall_bg 그림의 옥상 광고판: 글자 왼쪽 끝과 바탕선
const BG_BOARD_W := 62.0
const ROOF_BG_X := -80.0             # 옥상 화면에서 mall_bg 를 놓는 x

const COLOR_SKY := Color(0.1, 0.09, 0.15)
const COLOR_GROUND := Color(0.16, 0.13, 0.19)
const COLOR_WALL := Color(0.23, 0.21, 0.26)
const COLOR_STAIR := Color(0.14, 0.13, 0.17)
const COLOR_CLOSED := Color(0.11, 0.11, 0.14)
const COLOR_OCCUPIED := Color(0.1, 0.08, 0.09)
const COLOR_TEXT := Color(0.95, 0.93, 0.88)
const COLOR_DIM := Color(0.54, 0.51, 0.59)
const COLOR_LAMP := Color(0.95, 0.72, 0.29)
const COLOR_BLOOD := Color(0.82, 0.25, 0.18)
const COLOR_SHOOTER := Color(0.85, 0.54, 0.23)
## 좀비 종류별 [머리, 몸] 색. 일반, 러너, 덩치, 비명꾼, 보스
const ZOMBIE_COLORS := {
	"n": [Color("#a7bf72"), Color("#4f5a3a")],
	"r": [Color("#c7d27a"), Color("#6d7a3a")],
	"b": [Color("#93a866"), Color("#3e4a2c")],
	"s": [Color("#d8c0d8"), Color("#5a3a5a")],
	"boss": [Color("#c9d48a"), Color("#6b3a3a")],
}
const RESOURCE_COLORS := {
	"food": Color(0.72, 0.45, 0.24),
	"scrap": Color(0.49, 0.54, 0.59),
	"meds": Color(0.31, 0.61, 0.53),
}

const ZOMBIE_SHEETS := {"n": "zombie_normal", "r": "zombie_runner", "b": "zombie_brute", "s": "zombie_screamer", "boss": "zombie_boss"}

var _t: float = 0.0
var _flash: float = 0.0
var fire_left: float = 0.0          # 화염병 효과가 남은 시간. main.gd 가 정한다.
var cam_x: float = DEFAULT_CAM      # 보이는 영역의 왼쪽 x. 처음에는 방어선과 좀비 길이 보이게
var _press_at := Vector2.ZERO
var _pressed := false
var _dragging := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP


func _process(delta: float) -> void:
	_t += delta
	_flash = max(0.0, _flash - delta)
	fire_left = max(0.0, fire_left - delta)
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	# 끌면 좌우로 보고, 끌지 않고 떼면 탭 공격
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_pressed = true
			_dragging = false
			_press_at = event.position
		else:
			if _pressed and not _dragging and GameState.tap_attack():
				_flash = 0.18
			_pressed = false
		accept_event()
	elif event is InputEventMouseMotion and _pressed:
		if not _dragging and event.position.distance_to(_press_at) > 8.0:
			_dragging = true
		if _dragging:
			cam_x = clampf(cam_x - event.relative.x / ZOOM, 0.0, WORLD_W - VIEW_W)
		accept_event()


func _r(x: float, y: float, w: float, h: float, col: Color) -> void:
	draw_rect(Rect2(round(x), round(y), w, h), col)


func _person(x: float, y: float, col: Color) -> void:
	_r(x + 1, y, 4, 4, Color(0.91, 0.76, 0.6))
	_r(x, y + 4, 6, 6, col)
	_r(x + 1, y + 10, 2, 4, Color(0.16, 0.14, 0.2))
	_r(x + 3, y + 10, 2, 4, Color(0.16, 0.14, 0.2))


## 스프라이트로 그린다. 시트가 없으면 false.
func _sprite(sheet_name: String, pos: Vector2, tag: String, t: float) -> bool:
	var sheet := AseSheet.get_sheet(sheet_name)
	if sheet == null:
		return false
	sheet.draw(self, pos, tag, t)
	return true


func _sprite_frame(sheet_name: String, pos: Vector2, index: int) -> bool:
	var sheet := AseSheet.get_sheet(sheet_name)
	if sheet == null:
		return false
	sheet.draw_frame(self, pos, index)
	return true


## 생존자 한 명. (x, y) 는 예전 6×14 사각형의 왼쪽 위: 발 가운데는 (x+3, y+14).
func _survivor(p: Dictionary, x: float, y: float, pose: String, phase: float, fallback: Color) -> void:
	var sheet := AseSheet.get_sheet("survivor_" + str(p["job"]))
	if sheet == null:
		_person(x, y, fallback)
		return
	var size := sheet.frame_size
	sheet.draw(self, Vector2(x + 3.0 - round(size.x / 2.0), y + 14.0 - size.y), pose, _t + phase)


## 좀비 한 마리. 발 가운데가 (fx, fy). 그림은 오른쪽을 보므로 뒤집어 왼쪽(바리케이드)을 보게 한다.
func _zombie_sprite(fx: float, fy: float, kind: String, attacking: bool, phase: float) -> float:
	var sheet := AseSheet.get_sheet(ZOMBIE_SHEETS[kind])
	if sheet == null:
		_zombie(fx - 3.0, fy - 14.0, kind)
		return 14.0 * (2.0 if kind == "boss" else 1.0)
	var size := sheet.frame_size
	sheet.draw(self, Vector2(fx - round(size.x / 2.0), fy - size.y), "attack" if attacking else "walk", _t + phase, true)
	return size.y


func _zombie(x: float, y: float, kind: String) -> void:
	var s := 2.0 if kind == "boss" else (1.4 if kind == "b" else 1.0)
	var bob := 1.0 if sin(_t * 8.0 + x) > 0.0 else 0.0
	var top := y + bob - (s - 1.0) * 8.0
	var cols: Array = ZOMBIE_COLORS[kind]
	_r(x + s, top, 4 * s, 4 * s, cols[0])
	_r(x, top + 4 * s, 6 * s, 6 * s, cols[1])
	_r(x + 1, y + 10, 2, 4, Color(0.23, 0.2, 0.16))
	_r(x + 3, y + 10, 2, 4, Color(0.23, 0.2, 0.16))
	if kind == "s" and sin(_t * 16.0) > 0.0:
		_r(x + 6, y - 2, 3, 1, Color("#f0e0f0"))


func _draw() -> void:
	var font := get_theme_default_font()
	var gs := GameState
	draw_set_transform(Vector2(-cam_x * ZOOM, 0), 0.0, Vector2(ZOOM, ZOOM))
	if gs.roof:
		cam_x = 0.0
		_draw_roof(font)
	else:
		_draw_corridor(font)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var full := Rect2(Vector2.ZERO, size)
	if gs.blackout_left > 0.0:
		draw_rect(full, Color(0, 0, 0, 0.45))
	if _flash > 0.0:
		draw_rect(full, Color(1, 0.91, 0.63, _flash))
	# 화면 밖(오른쪽)에서 오는 좀비 수
	if not gs.roof:
		var right := cam_x + VIEW_W
		var hidden := 0
		for z in gs.zombies:
			if PATH_X + float(z["x"]) * PATH_SCALE > right:
				hidden += 1
		if hidden > 0:
			draw_string(font, Vector2(size.x - 70, size.y * 0.45), "좀비 %d >" % hidden, HORIZONTAL_ALIGNMENT_RIGHT, 64, 16, COLOR_BLOOD)
		if cam_x < DEFAULT_CAM - 30.0:
			draw_string(font, Vector2(size.x - 120, size.y * 0.62), "방어선 >", HORIZONTAL_ALIGNMENT_RIGHT, 112, 14, COLOR_DIM)


## 옥상: 배경 그림의 옥상 부분과 헬기
func _draw_roof(font: Font) -> void:
	_r(0, 0, VIEW_W, VIEW_H, COLOR_SKY)
	if _sprite_frame("mall_bg", Vector2(ROOF_BG_X, 0), 0):
		draw_string(font, Vector2(BG_BOARD.x + ROOF_BG_X, BG_BOARD.y), "DEAD MALL", HORIZONTAL_ALIGNMENT_CENTER, BG_BOARD_W, 8, COLOR_BLOOD)
	else:
		_r(0, 50, VIEW_W, 60, COLOR_WALL)
	if not _sprite("heli", Vector2(33, 20 + sin(_t * 2.0)), "fly", _t):
		_r(37, 24, 34, 10, Color(0.29, 0.35, 0.23))
		_r(29, 21, 50, 2, Color(0.53, 0.53, 0.53))


func _draw_corridor(font: Font) -> void:
	var gs := GameState
	# 천장, 벽, 바닥
	_r(0, 0, WORLD_W, 12, Color("#15131d"))
	_r(0, 12, WORLD_W, FLOOR_Y - 12, COLOR_WALL)
	_r(0, 22, WORLD_W, 2, Color("#2f2b38"))
	for i in int(WORLD_W / 40.0) + 1:
		var lx := 12.0 + i * 40.0
		var on: bool = gs.blackout_left <= 0.0 and not (i == 3 and sin(_t * 23.0) > 0.6)
		_r(lx, 12, 14, 2, COLOR_LAMP if on else Color("#4a4436"))
		if on:
			draw_colored_polygon(PackedVector2Array([Vector2(lx, 14), Vector2(lx + 14, 14), Vector2(lx + 24, 40), Vector2(lx - 10, 40)]),
				Color(1, 0.85, 0.5, 0.06))
	_r(0, FLOOR_Y, WORLD_W, VIEW_H - FLOOR_Y, Color("#38343f"))
	_r(0, FLOOR_Y, WORLD_W, 2, Color("#4a4553"))
	for i in int(WORLD_W / 16.0) + 2:
		var fx := i * 16.0
		draw_line(Vector2(fx, FLOOR_Y + 2), Vector2(fx - 14, VIEW_H), Color("#2e2a35"), 1.0)
	_r(0, 76, WORLD_W, 1, Color("#2e2a35"))
	# 왼쪽: 아래층으로 가는 계단 문
	_r(4, 34, 20, 28, Color("#100e16"))
	_r(4, 32, 20, 2, Color("#4a4553"))
	_r(9, 27, 10, 3, Color("#2f7a4a"))
	draw_string(font, Vector2(2, 22), "%dF" % gs.floor_no, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, COLOR_LAMP)
	# 오른쪽: 위층(좀비 점령)에서 내려오는 에스컬레이터
	draw_colored_polygon(PackedVector2Array([Vector2(ESC_X, FLOOR_Y), Vector2(ESC_X + 20, 12), Vector2(WORLD_W, 12), Vector2(WORLD_W, FLOOR_Y)]),
		Color("#1d1a24"))
	draw_line(Vector2(ESC_X - 4, FLOOR_Y), Vector2(ESC_X + 18, 8), Color("#6a6578"), 1.0)
	draw_line(Vector2(ESC_X + 2, FLOOR_Y), Vector2(ESC_X + 24, 8), Color("#4a4553"), 1.0)
	_r(ESC_X + 6, 14, 14, 1, Color(0.47, 0.08, 0.08, 0.8))
	if gs.floor_no < 5:
		draw_string(font, Vector2(ESC_X - 26, 22), "%dF 점령" % (gs.floor_no + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 7, COLOR_BLOOD)

	# 매장 두 칸
	var k := 0
	for s in gs.shops():
		if int(s["floor"]) != gs.floor_no or k >= SHOP_XS.size():
			continue
		var id: String = s["id"]
		var lvl: int = gs.shop_levels[id]
		var pos := Vector2(SHOP_XS[k], SHOP_Y)
		var rect := Rect2(pos, Vector2(74, 32))
		k += 1
		var drawn := false
		if lvl > 0:
			drawn = _sprite("shop_" + id, pos, "open", _t + k * 0.3)
		else:
			drawn = _sprite_frame("shop_closed", pos, 0)
		if not drawn:
			draw_rect(rect, RESOURCE_COLORS[s["resource"]] if lvl > 0 else COLOR_CLOSED)
		if lvl > 0:
			var workers: Array = gs.at(id)
			for i in min(workers.size(), 8):
				var job_match: bool = gs.job_cfg(workers[i]["job"])["resource"] == s["resource"]
				_survivor(workers[i], pos.x + 6 + i * 8, rect.end.y - 15, "work", i * 0.37,
					COLOR_LAMP if job_match else Color("#c9a35a"))
		var label: String = s["name"]
		if lvl > 0:
			label += " %d" % lvl
		draw_string(font, pos + Vector2(4, 9), label, HORIZONTAL_ALIGNMENT_LEFT, 66, 7, COLOR_TEXT if lvl > 0 else COLOR_DIM)
	# 쉬는 생존자: 계단 문 앞
	var idle: Array = gs.at("idle")
	for i in min(idle.size(), 4):
		_survivor(idle[i], 2 + i * 6, FEET_Y - 16 + (i % 2) * 2, "idle", i * 0.4, COLOR_DIM)

	# 바리케이드: 내구도에 따라 0 멀쩡, 1 금 감, 2 부서짐, 3 무너짐
	var ratio: float = clamp(gs.barricade_hp / gs.barricade_max_hp(), 0.0, 1.0)
	var bar_frame := 0 if ratio > 0.66 else (1 if ratio > 0.33 else (2 if ratio > 0.0 else 3))
	var bar_sheet := AseSheet.get_sheet("barricade")
	var bar_size := bar_sheet.frame_size if bar_sheet else Vector2(24, 10)
	var bar_y := FEET_Y + 1.0 - bar_size.y
	if not _sprite_frame("barricade", Vector2(BAR_X, bar_y), bar_frame):
		_r(BAR_X, bar_y + 4, 24, 6, Color(0.6, 0.48, 0.29))
	_r(BAR_X + 2, bar_y - 4, bar_size.x - 4, 2, Color("#1a1820"))
	_r(BAR_X + 2, bar_y - 4, (bar_size.x - 4) * ratio, 2, COLOR_LAMP if ratio > 0.35 else COLOR_BLOOD)
	if gs.shutter_left > 0.0 and not _sprite_frame("shutter", Vector2(BAR_X + 3, FEET_Y - 14), 0):
		for i in 5:
			_r(BAR_X - 1, FEET_Y - 14 + i * 3, 26, 2, Color("#9aa0a8"))

	# 좀비: 먼 것부터, 줄(깊이)별로
	var front_x := -1.0
	var order: Array = []
	for i in gs.zombies.size():
		order.append(i)
	order.sort_custom(func(a, b): return (a % 3) < (b % 3))
	for i in order:
		var z: Dictionary = gs.zombies[i]
		var zx := PATH_X + float(z["x"]) * PATH_SCALE
		if zx > WORLD_W + 20.0:
			continue
		var fy := FEET_Y - 2.0 + float(i % 3) * 3.0
		var kind: String = z["type"]
		var h := _zombie_sprite(zx, fy, kind, float(z["x"]) <= 0.0, i * 0.37)
		_r(zx - 4, fy - h - 3, 8 * max(0.0, float(z["hp"]) / float(z["max_hp"])), 1, COLOR_BLOOD)
		if front_x < 0.0 or zx < front_x:
			front_x = zx

	# 사수: 바리케이드 뒤 두 줄. 쏠 때 가장 가까운 좀비로 총알 줄
	var gunners: Array = gs.shooters()
	var shooting: bool = gs.wave_active and front_x > 0.0
	for i in min(gunners.size(), 8):
		var gx := GUN_X + (i % 4) * 9.0 + int(i / 4.0) * 4.0
		var gy := FEET_Y - 16 - int(i / 4.0) * 3.0
		_survivor(gunners[i], gx, gy, "shoot" if shooting else "idle", i * 0.21, COLOR_SHOOTER)
		if shooting and fmod(_t * 7.0 + i * 0.37, 1.0) < 0.18:
			var mz := Vector2(gx + 11, gy + 8)
			draw_line(mz, Vector2(front_x, FEET_Y - 10 + (i % 3)), Color(1, 0.85, 0.45, 0.7), 1.0)
	# 수리 담당: 바리케이드 바로 뒤
	var crew: Array = gs.at("repair")
	var fixing: bool = gs.wave_active or gs.barricade_hp < gs.barricade_max_hp()
	for i in min(crew.size(), 4):
		var rx := BAR_X - 8 + (i % 2) * 5
		_survivor(crew[i], rx, FEET_Y - 13 + int(i / 2.0) * 2, "repair" if fixing else "idle", i * 0.5,
			Color("#5a8fc0") if crew[i]["job"] == "mech" else Color("#7aa0c0"))
		if fixing and sin(_t * 10.0 + i) > 0.7:
			_r(rx + 6, FEET_Y - 8, 2, 1, Color("#e0e0e0"))

	if fire_left > 0.0:
		_sprite("fx_fire", Vector2(PATH_X, FEET_Y - 16), "burn", _t)
		_sprite("fx_fire", Vector2(PATH_X + 22, FEET_Y - 16), "burn", _t + 0.2)
