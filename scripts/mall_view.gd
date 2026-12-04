extends Control
## 쇼핑몰 단면도를 임시 도트(사각형)로 그린다. 270×240 논리 좌표를 2배로 키워 그린다.
## 왼쪽은 계단실: 좀비가 위층에서 계단을 타고 내려와 현재 층 바리케이드를 공격한다.
## res://art/export 에 Aseprite 내보내기 파일이 있으면 그 스프라이트로 그리고, 없으면 사각형으로 그린다.
## 파일 이름과 크기는 art/README.md 참고.

const SCALE := 2.0
const GROUND_Y := 230.0
const FLOOR_H := 36.0
const BUILDING_X := 104.0
const SLOT_W := 78.0
const STAIR_X := 72.0
const BG_BOARD := Vector2(180, 15)   # 배경 그림의 옥상 광고판: 글자 왼쪽 끝과 바탕선
const BG_BOARD_W := 62.0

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


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP


func _process(delta: float) -> void:
	_t += delta
	_flash = max(0.0, _flash - delta)
	fire_left = max(0.0, fire_left - delta)
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if GameState.tap_attack():
			_flash = 0.18
			accept_event()


func _floor_top(n: int) -> float:
	return GROUND_Y - n * FLOOR_H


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


## 생존자 한 명. (x, y) 는 예전 6×14 사각형의 왼쪽 위. 스프라이트는 크기와 상관없이 발 가운데를 맞춘다.
func _survivor(p: Dictionary, x: float, y: float, pose: String, phase: float, fallback: Color) -> void:
	var sheet := AseSheet.get_sheet("survivor_" + str(p["job"]))
	if sheet == null:
		_person(x, y, fallback)
		return
	var size := sheet.frame_size
	sheet.draw(self, Vector2(x + 3.0 - round(size.x / 2.0), y + 14.0 - size.y), pose, _t + phase)


func _zombie_sprite(x: float, y: float, kind: String, attacking: bool, phase: float) -> void:
	var sheet := AseSheet.get_sheet(ZOMBIE_SHEETS[kind])
	if sheet == null:
		_zombie(x, y, kind)
		return
	var size := sheet.frame_size
	sheet.draw(self, Vector2(x - (size.x - 6.0) / 2.0, y + 14.0 - size.y), "attack" if attacking else "walk", _t + phase)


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
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(SCALE, SCALE))
	var gs := GameState

	# 하늘, 건물, 계단실 (배경 한 장)
	var top5 := _floor_top(5)
	# 배경 그림에는 옥상 광고판과 헬기장(H)이 그려져 있다. 광고판에 게임 이름을 쓰고 헬기는 헬기장에 내린다.
	var heli_x := BUILDING_X + 10
	if _sprite_frame("mall_bg", Vector2.ZERO, 0):
		draw_string(font, Vector2(BG_BOARD.x, BG_BOARD.y), "DEAD MALL", HORIZONTAL_ALIGNMENT_CENTER, BG_BOARD_W, 8, COLOR_BLOOD)
	else:
		heli_x = BUILDING_X + 108
		_r(0, 0, 270, 240, COLOR_SKY)
		_r(190, 16, 9, 9, Color(0.91, 0.89, 0.78))
		_r(0, GROUND_Y, 270, 10, COLOR_GROUND)
		_r(STAIR_X - 2, top5 - 14, BUILDING_X + SLOT_W * 2 - STAIR_X + 6, FLOOR_H * 5 + 14, COLOR_WALL)
		_r(STAIR_X, top5, 28, FLOOR_H * 5, COLOR_STAIR)
		draw_string(font, Vector2(BUILDING_X + 52, top5 - 4), "DEAD MALL", HORIZONTAL_ALIGNMENT_LEFT, -1, 8, COLOR_BLOOD)
		draw_string(font, Vector2(BUILDING_X + 129, top5 - 5), "H", HORIZONTAL_ALIGNMENT_LEFT, -1, 8, COLOR_LAMP)
	if gs.roof and not _sprite("heli", Vector2(heli_x, top5 - 30), "fly", _t):
		_r(BUILDING_X + 112, top5 - 26, 34, 10, Color(0.29, 0.35, 0.23))
		_r(BUILDING_X + 104, top5 - 29, 50, 2, Color(0.53, 0.53, 0.53))

	# 층과 매장
	for n in range(1, 6):
		var occupied: bool = n > gs.floor_no and not gs.roof
		var current: bool = n == gs.floor_no and not gs.roof
		var k := 0
		for s in gs.shops():
			if int(s["floor"]) != n:
				continue
			var id: String = s["id"]
			var lvl: int = gs.shop_levels[id]
			var rect := Rect2(BUILDING_X + k * SLOT_W + 2, _floor_top(n) + 2, SLOT_W - 4, FLOOR_H - 4)
			k += 1
			var drawn := false
			if occupied:
				drawn = _sprite("shop_occupied", rect.position, "idle", _t + k)
			elif lvl > 0:
				drawn = _sprite("shop_" + id, rect.position, "open", _t + k * 0.3)
			else:
				drawn = _sprite_frame("shop_closed", rect.position, 0)
			if not drawn:
				var fill: Color = COLOR_OCCUPIED
				if not occupied:
					fill = RESOURCE_COLORS[s["resource"]] if lvl > 0 else COLOR_CLOSED
				draw_rect(rect, fill)
				if occupied:
					for i in 3:
						_r(rect.position.x + 10 + i * 20, rect.end.y - 14, 6, 12, Color(0.24, 0.29, 0.19))
			if lvl > 0 and not occupied:
				var workers: Array = gs.at(id)
				for i in min(workers.size(), 8):
					var job_match: bool = gs.job_cfg(workers[i]["job"])["resource"] == s["resource"]
					_survivor(workers[i], rect.position.x + 4 + i * 8, rect.end.y - 15, "work", i * 0.37,
						COLOR_LAMP if job_match else Color("#c9a35a"))
			var label: String = s["name"]
			if lvl > 0 and not occupied:
				label += " %d" % lvl
			draw_string(font, rect.position + Vector2(3, 9), label, HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 4, 7,
				Color(0.42, 0.29, 0.29) if occupied else (COLOR_TEXT if lvl > 0 else COLOR_DIM))
		var tag_col: Color = COLOR_LAMP if current else (COLOR_BLOOD if occupied else COLOR_DIM)
		draw_string(font, Vector2(STAIR_X - 16, _floor_top(n) + 20), "%dF" % n, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, tag_col)
		if occupied:
			draw_rect(Rect2(BUILDING_X, _floor_top(n), SLOT_W * 2, FLOOR_H), Color(0.47, 0.08, 0.08, 0.18))

	if not gs.roof:
		# 방어선: 현재 층 계단 입구
		var by := _floor_top(gs.floor_no) + 2
		var ratio: float = clamp(gs.barricade_hp / gs.barricade_max_hp(), 0.0, 1.0)
		# 바리케이드: 내구도에 따라 0 멀쩡, 1 금 감, 2 부서짐, 3 무너짐
		var bar_frame := 0 if ratio > 0.66 else (1 if ratio > 0.33 else (2 if ratio > 0.0 else 3))
		if not _sprite_frame("barricade", Vector2(STAIR_X + 2, by - 7), bar_frame):
			_r(STAIR_X + 2, by, 24, 3, Color(0.6, 0.48, 0.29))
		_r(STAIR_X + 2, by + 4, 24 * ratio, 2, COLOR_LAMP if ratio > 0.35 else COLOR_BLOOD)
		if gs.shutter_left > 0.0 and not _sprite_frame("shutter", Vector2(STAIR_X + 1, by - 12), 0):
			for i in 5:
				_r(STAIR_X + 1, by - 12 + i * 3, 26, 2, Color("#9aa0a8"))
		var gunners: Array = gs.shooters()
		for i in min(gunners.size(), 8):
			_survivor(gunners[i], STAIR_X + 3 + (i % 4) * 4, by + 6 + int(i / 4.0) * 2,
				"shoot" if gs.wave_active else "idle", i * 0.21, COLOR_SHOOTER)
		# 수리 담당은 바리케이드 오른쪽에
		var crew: Array = gs.at("repair")
		var fixing: bool = gs.wave_active or gs.barricade_hp < gs.barricade_max_hp()
		for i in min(crew.size(), 4):
			var rx := STAIR_X + 20 + (i % 2) * 4
			_survivor(crew[i], rx, by + 6 + int(i / 2.0) * 3, "repair" if fixing else "idle", i * 0.5,
				Color("#5a8fc0") if crew[i]["job"] == "mech" else Color("#7aa0c0"))
			if gs.wave_active and sin(_t * 10.0 + i) > 0.7:
				_r(rx, by + 3, 3, 1, Color("#e0e0e0"))
		var door := gs.c("door_distance")
		for z in gs.zombies:
			var zx := float(z["x"])
			if zx > door:
				continue
			var zy := by - 14 - zx * 0.11
			var xx := STAIR_X + 6 + (int(zx / 20.0) % 2) * 10
			if zy < top5 - 20:
				continue
			var kind: String = z["type"]
			_zombie_sprite(xx, zy, kind, zx <= 0.0, zx * 0.013)
			_r(xx, zy - 3 - (8 if kind == "boss" else 0), 6 * max(0.0, float(z["hp"]) / float(z["max_hp"])), 1, COLOR_BLOOD)

		if fire_left > 0.0:
			_sprite("fx_fire", Vector2(STAIR_X + 2, by - 18), "burn", _t)
			_sprite("fx_fire", Vector2(STAIR_X + 2, by - 34), "burn", _t + 0.2)

	if gs.blackout_left > 0.0:
		draw_rect(Rect2(0, 0, 270, 240), Color(0, 0, 0, 0.45))
	if _flash > 0.0:
		draw_rect(Rect2(0, 0, 270, 240), Color(1, 0.91, 0.63, _flash))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
