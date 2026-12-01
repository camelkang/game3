extends Node
## 게임 상태, 밸런스 계산, 웨이브 시뮬레이션, 저장과 오프라인 보상을 맡는다.
## 수치는 모두 res://data/balance.json 에서 읽는다. 밸런스는 그 파일만 고치면 된다.

signal structure_changed
signal wave_ended(won: bool, amount: float)
signal toast(text: String)

const SAVE_PATH := "user://save.json"
const CONFIG_PATH := "res://data/balance.json"
const SAVE_VERSION := 1
const RESOURCES := ["food", "scrap", "meds"]
const RESOURCE_NAMES := {"food": "식량", "scrap": "고철", "meds": "약품"}
## 좀비가 출발하는 곳에서 정문까지의 거리 (게임 단위)
const DOOR_DISTANCE := 300.0
const ZOMBIE_SPACING := 28.0

var cfg: Dictionary = {}
var res: Dictionary = {}
var shop_levels: Dictionary = {}   # id -> 레벨, 0이면 닫힘
var shop_workers: Dictionary = {}  # id -> 배치된 생존자 수
var survivors: int = 0             # 전체 생존자 수 (사수와 일꾼 포함)
var shooters: int = 0              # 옥상 사수 수
var recruits: int = 0              # 모집 횟수 (비용 계산용)
var barricade_level: int = 1
var barricade_hp: float = 0.0
var wave: int = 1
var best_wave: int = 1
var wave_timer: float = 0.0
var wave_active: bool = false
var zombies: Array = []            # 각 원소: {"x": 정문까지 거리, "hp": float, "max_hp": float}
var hope: int = 0                  # 탈출(환생)로 얻는 영구 포인트
var expedition_left: float = 0.0   # 0보다 크면 원정 중
var expeditions_done: int = 0
var pending_offline: Dictionary = {}  # 메인 화면이 띄울 오프라인 보상

var _save_timer: float = 0.0


func _ready() -> void:
	_load_config()
	_new_run()
	load_game()


func _load_config() -> void:
	var f := FileAccess.open(CONFIG_PATH, FileAccess.READ)
	if f == null:
		push_error("밸런스 파일을 열 수 없습니다: " + CONFIG_PATH)
		return
	var parsed = JSON.parse_string(f.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("밸런스 파일 형식이 잘못되었습니다")
		return
	cfg = parsed


func c(key: String) -> float:
	return float(cfg[key])


func shops() -> Array:
	return cfg["shops"]


func shop_cfg(id: String) -> Dictionary:
	for s in shops():
		if s["id"] == id:
			return s
	return {}


func _new_run() -> void:
	res = {"food": 0.0, "scrap": 0.0, "meds": 0.0}
	shop_levels.clear()
	shop_workers.clear()
	for s in shops():
		shop_levels[s["id"]] = 1 if float(s["open_cost"]) <= 0.0 else 0
		shop_workers[s["id"]] = 0
	survivors = int(c("start_survivors"))
	shooters = int(c("start_shooters"))
	recruits = 0
	barricade_level = 1
	barricade_hp = barricade_max_hp()
	wave = 1
	best_wave = 1
	wave_timer = c("wave_interval_sec")
	wave_active = false
	zombies.clear()
	expedition_left = 0.0
	expeditions_done = 0


# ---------------------------------------------------------------- 계산

func hope_mult() -> float:
	return 1.0 + hope * c("hope_bonus_per_point")


func shop_rate(id: String) -> float:
	var lvl: int = shop_levels[id]
	if lvl <= 0:
		return 0.0
	var s := shop_cfg(id)
	var workers: int = shop_workers[id]
	return float(s["base_rate"]) * lvl * pow(c("rate_growth_per_level"), lvl - 1) \
		* (1.0 + c("survivor_bonus") * workers) * hope_mult()


func rate_of(resource: String) -> float:
	var total := 0.0
	for s in shops():
		if s["resource"] == resource:
			total += shop_rate(s["id"])
	return total


func open_cost(id: String) -> float:
	return float(shop_cfg(id)["open_cost"])


func upgrade_cost(id: String) -> float:
	var lvl: int = shop_levels[id]
	return c("upgrade_cost_base") * float(shop_cfg(id)["cost_mult"]) * pow(c("upgrade_cost_growth"), lvl - 1)


func recruit_cost() -> float:
	return c("recruit_cost_base") * pow(c("recruit_cost_growth"), recruits)


func barricade_max_hp() -> float:
	return c("barricade_hp_base") * pow(c("barricade_hp_per_level"), barricade_level - 1)


func barricade_cost() -> float:
	return c("barricade_cost_base") * pow(c("barricade_cost_growth"), barricade_level - 1)


func expedition_cost() -> float:
	return c("expedition_cost_meds") * pow(c("expedition_cost_growth"), expeditions_done)


func expedition_scrap() -> float:
	return c("expedition_scrap_base") * pow(c("wave_reward_growth"), expeditions_done)


func shooter_dps() -> float:
	return shooters * c("shooter_dps")


func workers_total() -> int:
	var n := 0
	for id in shop_workers:
		n += int(shop_workers[id])
	return n


func idle_survivors() -> int:
	return survivors - shooters - workers_total()


func wave_reward() -> float:
	return c("wave_reward_base") * pow(c("wave_reward_growth"), wave - 1)


func can_escape() -> bool:
	return best_wave >= int(c("escape_min_wave"))


func hope_on_escape() -> int:
	return int(floor(best_wave / 5.0))


# ---------------------------------------------------------------- 행동

func open_shop(id: String) -> bool:
	var cost := open_cost(id)
	if shop_levels[id] > 0 or res["scrap"] < cost:
		return false
	res["scrap"] -= cost
	shop_levels[id] = 1
	structure_changed.emit()
	return true


func upgrade_shop(id: String) -> bool:
	var cost := upgrade_cost(id)
	if shop_levels[id] <= 0 or res["scrap"] < cost:
		return false
	res["scrap"] -= cost
	shop_levels[id] += 1
	return true


func recruit() -> bool:
	var cost := recruit_cost()
	if res["food"] < cost:
		return false
	res["food"] -= cost
	recruits += 1
	survivors += 1
	return true


## id 가 "roof" 이면 옥상 사수, 아니면 매장 일꾼. delta 는 +1 또는 -1.
func assign(id: String, delta: int) -> bool:
	if delta > 0 and idle_survivors() <= 0:
		return false
	if id == "roof":
		if shooters + delta < 0:
			return false
		shooters += delta
		return true
	if shop_levels.get(id, 0) <= 0:
		return false
	var current: int = shop_workers[id]
	if current + delta < 0:
		return false
	shop_workers[id] = current + delta
	return true


func upgrade_barricade() -> bool:
	var cost := barricade_cost()
	if res["scrap"] < cost:
		return false
	res["scrap"] -= cost
	barricade_level += 1
	barricade_hp = barricade_max_hp()
	return true


func start_expedition() -> bool:
	var cost := expedition_cost()
	if expedition_left > 0.0 or res["meds"] < cost:
		return false
	res["meds"] -= cost
	expedition_left = c("expedition_sec")
	return true


func escape() -> bool:
	if not can_escape():
		return false
	var gained := hope_on_escape()
	hope += gained
	_new_run()
	save_game()
	structure_changed.emit()
	toast.emit("탈출 성공! 희망 +%d" % gained)
	return true


## 화면을 탭하면 가장 앞의 좀비에게 피해를 준다. 웨이브 중이 아니면 false.
func tap_attack() -> bool:
	if not wave_active or zombies.is_empty():
		return false
	_damage_front(c("tap_damage"))
	return true


# ---------------------------------------------------------------- 시간 흐름

func _process(delta: float) -> void:
	if cfg.is_empty():
		return
	for r in RESOURCES:
		res[r] += rate_of(r) * delta

	if wave_active:
		_tick_wave(delta)
	else:
		barricade_hp = min(barricade_max_hp(), barricade_hp + c("barricade_repair_per_sec") * barricade_level * delta)
		wave_timer -= delta
		if wave_timer <= 0.0:
			_start_wave()

	if expedition_left > 0.0:
		expedition_left -= delta
		if expedition_left <= 0.0:
			_finish_expedition()

	_save_timer += delta
	if _save_timer >= 10.0:
		_save_timer = 0.0
		save_game()


func _start_wave() -> void:
	wave_active = true
	zombies.clear()
	var count := int(c("zombie_base_count")) + wave
	var hp := c("zombie_hp_base") * pow(c("zombie_hp_growth"), wave - 1)
	for i in count:
		zombies.append({"x": DOOR_DISTANCE + i * ZOMBIE_SPACING, "hp": hp, "max_hp": hp})
	toast.emit("웨이브 %d 시작! 화면을 탭해서 사격" % wave)


func _tick_wave(delta: float) -> void:
	var speed := c("zombie_speed")
	var zdps := c("zombie_dps_base") * pow(c("zombie_dps_growth"), wave - 1)
	for z in zombies:
		z["x"] = max(0.0, float(z["x"]) - speed * delta)
		if z["x"] <= 0.0:
			barricade_hp -= zdps * delta

	# 사수는 사거리 안(화면 안)에 들어온 가장 앞의 좀비를 쏜다
	if shooters > 0 and not zombies.is_empty() and float(_front()["x"]) <= DOOR_DISTANCE:
		_damage_front(shooter_dps() * delta)

	if barricade_hp <= 0.0:
		_end_wave(false)
	elif zombies.is_empty():
		_end_wave(true)


func _front() -> Dictionary:
	var best: Dictionary = zombies[0]
	for z in zombies:
		if float(z["x"]) < float(best["x"]):
			best = z
	return best


func _damage_front(amount: float) -> void:
	if zombies.is_empty():
		return
	var z := _front()
	z["hp"] = float(z["hp"]) - amount
	if z["hp"] <= 0.0:
		zombies.erase(z)


func _end_wave(won: bool) -> void:
	wave_active = false
	zombies.clear()
	wave_timer = c("wave_interval_sec")
	if won:
		var reward := wave_reward()
		res["food"] += reward
		res["scrap"] += reward
		wave += 1
		best_wave = max(best_wave, wave)
		wave_ended.emit(true, reward)
	else:
		var loss := c("wave_loss_ratio")
		for r in RESOURCES:
			res[r] *= (1.0 - loss)
		barricade_hp = barricade_max_hp() * 0.5
		wave_ended.emit(false, loss)


func _finish_expedition() -> void:
	expedition_left = 0.0
	var scrap := expedition_scrap()
	res["scrap"] += scrap
	survivors += 1
	expeditions_done += 1
	toast.emit("원정대 귀환! 생존자 +1, 고철 +%s" % fmt(scrap))


# ---------------------------------------------------------------- 저장

func save_game() -> void:
	var data := {
		"version": SAVE_VERSION,
		"time": Time.get_unix_time_from_system(),
		"res": res,
		"shop_levels": shop_levels,
		"shop_workers": shop_workers,
		"survivors": survivors,
		"shooters": shooters,
		"recruits": recruits,
		"barricade_level": barricade_level,
		"barricade_hp": barricade_hp,
		"wave": wave,
		"best_wave": best_wave,
		"wave_timer": wave_timer,
		"hope": hope,
		"expedition_left": expedition_left,
		"expeditions_done": expeditions_done,
	}
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(data))


func load_game() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		return
	var d = JSON.parse_string(f.get_as_text())
	if typeof(d) != TYPE_DICTIONARY:
		return
	for r in RESOURCES:
		res[r] = float(d.get("res", {}).get(r, 0.0))
	var levels: Dictionary = d.get("shop_levels", {})
	var workers: Dictionary = d.get("shop_workers", {})
	for id in shop_levels.keys():
		shop_levels[id] = int(levels.get(id, shop_levels[id]))
		shop_workers[id] = int(workers.get(id, 0))
	survivors = int(d.get("survivors", survivors))
	shooters = int(d.get("shooters", shooters))
	recruits = int(d.get("recruits", 0))
	barricade_level = int(d.get("barricade_level", 1))
	barricade_hp = float(d.get("barricade_hp", barricade_max_hp()))
	wave = int(d.get("wave", 1))
	best_wave = int(d.get("best_wave", wave))
	wave_timer = float(d.get("wave_timer", c("wave_interval_sec")))
	hope = int(d.get("hope", 0))
	expedition_left = float(d.get("expedition_left", 0.0))
	expeditions_done = int(d.get("expeditions_done", 0))
	_apply_offline(float(d.get("time", Time.get_unix_time_from_system())))


## 앱을 꺼 둔 동안의 생산만 계산한다. 웨이브는 진행하지 않는다.
func _apply_offline(saved_time: float) -> void:
	var elapsed: float = clamp(Time.get_unix_time_from_system() - saved_time, 0.0, c("offline_cap_sec"))
	if elapsed < c("offline_min_sec"):
		return
	var gains := {}
	for r in RESOURCES:
		gains[r] = rate_of(r) * elapsed
		res[r] += gains[r]
	if expedition_left > 0.0:
		expedition_left = max(0.01, expedition_left - elapsed)
	pending_offline = {"seconds": elapsed, "gains": gains}


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_APPLICATION_PAUSED:
		save_game()


## 큰 수 표기: 999, 1.23K, 4.56M, 7.89B, 1.00T, 그 다음은 aa, ab ...
static func fmt(n: float) -> String:
	if n < 1000.0:
		return str(int(floor(n)))
	var units := ["K", "M", "B", "T"]
	var i := -1
	var v := n
	while v >= 1000.0 and i < 600:
		v /= 1000.0
		i += 1
	var suffix := ""
	if i < units.size():
		suffix = units[i]
	else:
		var k := i - units.size()
		suffix = char(97 + int(k / 26.0)) + char(97 + k % 26)
	return "%.2f%s" % [v, suffix]
