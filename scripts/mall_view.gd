extends Control
## 쇼핑몰 단면도를 임시 사각형으로 그린다.
## Aseprite 도트가 준비되면 이 그림을 스프라이트로 바꾼다.
## 탭하면 가장 앞의 좀비에게 긴급 사격을 한다.

const GROUND_Y := 440.0
const FLOOR_H := 110.0
const BUILDING_X := 200.0
const SLOT_W := 160.0
const DOOR_X := 196.0
## 좀비 거리(게임 단위)를 화면 픽셀로 바꾸는 비율
const DIST_TO_PX := 0.6

const COLOR_SKY := Color(0.13, 0.14, 0.2)
const COLOR_GROUND := Color(0.16, 0.13, 0.11)
const COLOR_WALL := Color(0.3, 0.29, 0.3)
const COLOR_CLOSED := Color(0.18, 0.18, 0.2)
const COLOR_LINE := Color(0.05, 0.05, 0.06)
const COLOR_TEXT := Color(0.95, 0.93, 0.88)
const COLOR_SURVIVOR := Color(0.95, 0.8, 0.45)
const COLOR_ZOMBIE := Color(0.45, 0.6, 0.35)
const COLOR_HP := Color(0.85, 0.2, 0.2)
const RESOURCE_COLORS := {
	"food": Color(0.55, 0.35, 0.2),
	"scrap": Color(0.35, 0.4, 0.45),
	"meds": Color(0.25, 0.45, 0.4),
}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP


func _process(_delta: float) -> void:
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if GameState.tap_attack():
			accept_event()


func _draw() -> void:
	var font := get_theme_default_font()
	draw_rect(Rect2(0, 0, size.x, size.y), COLOR_SKY)
	draw_rect(Rect2(0, GROUND_Y, size.x, size.y - GROUND_Y), COLOR_GROUND)

	# 건물 외벽 (3층 + 옥상)
	var top_y := GROUND_Y - FLOOR_H * 3.0
	draw_rect(Rect2(BUILDING_X, top_y - 20.0, SLOT_W * 2.0, FLOOR_H * 3.0 + 20.0), COLOR_WALL)

	# 매장
	var slot_by_floor := {}
	for s in GameState.shops():
		var f: int = int(s["floor"])
		var slot: int = slot_by_floor.get(f, 0)
		slot_by_floor[f] = slot + 1
		var rect := Rect2(BUILDING_X + slot * SLOT_W + 4.0, GROUND_Y - (f + 1) * FLOOR_H + 4.0, SLOT_W - 8.0, FLOOR_H - 8.0)
		_draw_shop(font, rect, s)

	# 옥상 사수
	for i in GameState.shooters:
		var x: float = BUILDING_X + 12.0 + i * 14.0
		if x > BUILDING_X + SLOT_W * 2.0 - 12.0:
			break
		draw_rect(Rect2(x, top_y - 36.0, 8.0, 16.0), COLOR_SURVIVOR)
	draw_string(font, Vector2(BUILDING_X + 4.0, top_y - 42.0), "옥상 사수 %d명" % GameState.shooters, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, COLOR_TEXT)

	# 정문과 바리케이드
	draw_rect(Rect2(DOOR_X, GROUND_Y - 80.0, 8.0, 80.0), Color(0.5, 0.42, 0.3))
	var ratio: float = clamp(GameState.barricade_hp / GameState.barricade_max_hp(), 0.0, 1.0)
	draw_rect(Rect2(DOOR_X - 40.0, GROUND_Y - 96.0, 80.0, 8.0), COLOR_LINE)
	draw_rect(Rect2(DOOR_X - 40.0, GROUND_Y - 96.0, 80.0 * ratio, 8.0), Color(0.8, 0.7, 0.3))
	draw_string(font, Vector2(DOOR_X - 40.0, GROUND_Y - 102.0), "바리케이드", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, COLOR_TEXT)

	# 좀비
	for z in GameState.zombies:
		var sx := DOOR_X - 16.0 - float(z["x"]) * DIST_TO_PX
		if sx < -16.0:
			continue
		draw_rect(Rect2(sx, GROUND_Y - 24.0, 12.0, 24.0), COLOR_ZOMBIE)
		var hp_ratio := float(z["hp"]) / float(z["max_hp"])
		draw_rect(Rect2(sx, GROUND_Y - 30.0, 12.0 * hp_ratio, 3.0), COLOR_HP)

	if GameState.wave_active:
		draw_string(font, Vector2(8.0, 24.0), "탭해서 긴급 사격!", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, COLOR_HP)


func _draw_shop(font: Font, rect: Rect2, s: Dictionary) -> void:
	var id: String = s["id"]
	var lvl: int = GameState.shop_levels[id]
	var fill: Color = RESOURCE_COLORS[s["resource"]] if lvl > 0 else COLOR_CLOSED
	draw_rect(rect, fill)
	draw_rect(rect, COLOR_LINE, false, 2.0)
	var title: String = s["name"]
	if lvl > 0:
		title += " Lv.%d" % lvl
	else:
		title += " (닫힘)"
	draw_string(font, rect.position + Vector2(6.0, 18.0), title, HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 12.0, 14, COLOR_TEXT)
	if lvl <= 0:
		return
	draw_string(font, rect.position + Vector2(6.0, 36.0), "%s/초" % GameState.fmt(GameState.shop_rate(id)), HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 12.0, 12, COLOR_TEXT)
	var workers: int = GameState.shop_workers[id]
	for i in workers:
		var x: float = rect.position.x + 8.0 + i * 12.0
		if x > rect.end.x - 12.0:
			break
		draw_rect(Rect2(x, rect.end.y - 22.0, 8.0, 16.0), COLOR_SURVIVOR)
