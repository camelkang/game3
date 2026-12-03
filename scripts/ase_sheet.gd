class_name AseSheet
extends RefCounted
## Aseprite "스프라이트 시트 내보내기" 결과(PNG + JSON)를 읽는다.
## JSON 은 배열(Array) 형식과 해시(Hash) 형식 둘 다 읽는다. 태그가 없으면 모든 프레임이 한 동작.
## 파일 위치: res://art/export/<이름>.png, <이름>.json

const EXPORT_DIR := "res://art/export/"

var texture: Texture2D
var frame_size: Vector2 = Vector2.ZERO
var regions: Array[Rect2] = []
var durations: Array[float] = []      # 초
var tags: Dictionary = {}             # 이름 -> Vector2i(시작, 끝)

static var _cache: Dictionary = {}


## 없으면 null. 같은 이름은 한 번만 읽는다.
static func get_sheet(sheet_name: String) -> AseSheet:
	if _cache.has(sheet_name):
		return _cache[sheet_name]
	var sheet := AseSheet.new()
	if not sheet._load(sheet_name):
		sheet = null
	_cache[sheet_name] = sheet
	return sheet


func _load(sheet_name: String) -> bool:
	var png := EXPORT_DIR + sheet_name + ".png"
	var json_path := EXPORT_DIR + sheet_name + ".json"
	if not ResourceLoader.exists(png) or not FileAccess.file_exists(json_path):
		return false
	texture = load(png)
	var f := FileAccess.open(json_path, FileAccess.READ)
	if texture == null or f == null:
		return false
	var data = JSON.parse_string(f.get_as_text())
	if typeof(data) != TYPE_DICTIONARY:
		push_warning("스프라이트 JSON 을 읽을 수 없습니다: " + json_path)
		return false
	var frames = data.get("frames", [])
	var list: Array = []
	if typeof(frames) == TYPE_DICTIONARY:
		for key in frames.keys():
			list.append(frames[key])
	else:
		list = frames
	for fr in list:
		var r: Dictionary = fr["frame"]
		regions.append(Rect2(float(r["x"]), float(r["y"]), float(r["w"]), float(r["h"])))
		durations.append(float(fr.get("duration", 100)) / 1000.0)
	if regions.is_empty():
		return false
	frame_size = regions[0].size
	var meta: Dictionary = data.get("meta", {})
	for t in meta.get("frameTags", []):
		tags[t["name"]] = Vector2i(int(t["from"]), int(t["to"]))
	return true


## 태그의 시작과 끝 프레임. 태그가 없으면 전체.
func tag_range(tag: String) -> Vector2i:
	if tags.has(tag):
		return tags[tag]
	return Vector2i(0, regions.size() - 1)


## 시간 t(초)에 보여줄 프레임 번호. 태그 안에서 반복한다.
func frame_at(tag: String, t: float) -> int:
	var r := tag_range(tag)
	var total := 0.0
	for i in range(r.x, r.y + 1):
		total += durations[i]
	if total <= 0.0:
		return r.x
	var left := fmod(t, total)
	for i in range(r.x, r.y + 1):
		left -= durations[i]
		if left < 0.0:
			return i
	return r.y


## canvas 에 그린다. pos 는 왼쪽 위. flip 이면 좌우 반전.
func draw(canvas: CanvasItem, pos: Vector2, tag: String, t: float, flip: bool = false, modulate: Color = Color.WHITE) -> void:
	draw_frame(canvas, pos, frame_at(tag, t), flip, modulate)


func draw_frame(canvas: CanvasItem, pos: Vector2, index: int, flip: bool = false, modulate: Color = Color.WHITE) -> void:
	var i := clampi(index, 0, regions.size() - 1)
	var rect := Rect2(pos.round(), frame_size)
	if flip:
		rect = Rect2(rect.position + Vector2(frame_size.x, 0), Vector2(-frame_size.x, frame_size.y))
	canvas.draw_texture_rect_region(texture, rect, regions[i], modulate)
