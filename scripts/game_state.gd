extends Node
## 게임 상태, 밸런스 계산, 웨이브 시뮬레이션, 저장과 오프라인 진행을 맡는다.
## 수치는 모두 res://data/balance.json 에서 읽는다. 밸런스는 그 파일만 고치면 된다.
## 규칙은 web-preview/index.html 과 같다. 한쪽을 고치면 다른 쪽도 같이 고친다.

signal structure_changed
signal wave_won(reward: float, boss: bool)
signal wave_lost
signal floor_reached(floor_no: int)
signal roof_reached
signal toast(text: String)

const SAVE_PATH := "user://save_v2.json"
const CONFIG_PATH := "res://data/balance.json"
const RESOURCES := ["food", "scrap", "meds"]
const RESOURCE_NAMES := {"food": "식량", "scrap": "고철", "meds": "약품"}
const ZOMBIE_SPACING := 26.0

var cfg: Dictionary = {}

# ---- 회차 상태 (탈출하면 초기화)
var res: Dictionary = {}
var shop_levels: Dictionary = {}   # id -> 레벨, 0이면 닫힘
var shop_workers: Dictionary = {}  # id -> 배치된 생존자 수
var survivors: int = 0             # 전체 생존자 수 (사수와 일꾼 포함)
var shooters: int = 0
var recruits: int = 0
var barricade_level: int = 1
var barricade_hp: float = 0.0
var gun_level: int = 1
var floor_no: int = 1              # 지금 방어 중인 층 (1~5)
var wave: int = 1                  # 그 층에서의 웨이브 번호 (1~100)
var roof: bool = false             # 옥상 도달 여부
var wave_timer: float = 0.0
var wave_active: bool = false
var zombies: Array = []            # {"x": 계단 입구까지 거리, "hp", "max_hp", "boss": bool}
var expedition_left: float = 0.0
var expeditions_done: int = 0

# ---- 영구 상태 (탈출해도 유지)
var hope_points: int = 0
var hope_levels: Dictionary = {}
var best_floor: int = 1
var runs: int = 0

var pending_offline: Dictionary = {}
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


func floors() -> Array:
	return cfg["floors"]


func hope_shop() -> Array:
	return cfg["hope_shop"]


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
	survivors = int(c("start_survivors")) + hope_level("friends")
	shooters = int(c("start_shooters"))
	recruits = 0
	barricade_level = 1
	gun_level = 1
	barricade_hp = barricade_max_hp()
	floor_no = 1
	wave = 1
	roof = false
	wave_timer = c("wave_interval_sec")
	wave_active = false
	zombies.clear()
	expedition_left = 0.0
	expeditions_done = 0


# ---------------------------------------------------------------- 계산

func hope_level(id: String) -> int:
	return int(hope_levels.get(id, 0))


## n층을 클리어했는지 (그 층의 패시브가 켜졌는지)
func cleared(n: int) -> bool:
	return floor_no > n or roof


## 1층 1웨이브부터 센 전체 웨이브 번호
func global_wave() -> int:
	return (floor_no - 1) * int(c("waves_per_floor")) + wave


func is_boss_wave() -> bool:
	return wave % 10 == 0


## 익숙한 계단: 이전 최고 층보다 아래에서는 2배 속도
func fast() -> bool:
	return hope_level("stairs") > 0 and floor_no < best_floor


func resource_mult(resource: String) -> float:
	var m := 1.0 + 0.1 * hope_level("instinct")
	if cleared(1) and (resource == "food" or resource == "scrap"):
		m *= 1.25
	if cleared(2) and resource == "meds":
		m *= 1.25
	return m


func worker_bonus() -> float:
	return c("survivor_bonus") + (0.1 if cleared(4) else 0.0)


func shop_rate(id: String) -> float:
	var lvl: int = shop_levels[id]
	if lvl <= 0:
		return 0.0
	var s := shop_cfg(id)
	var workers: int = shop_workers[id]
	return float(s["base_rate"]) * lvl * pow(c("rate_growth_per_level"), lvl - 1) \
		* (1.0 + worker_bonus() * workers) * resource_mult(s["resource"])


func rate_of(resource: String) -> float:
	var total := 0.0
	for s in shops():
		if s["resource"] == resource:
			total += shop_rate(s["id"])
	return total


func can_open_floor(id: String) -> bool:
	return int(shop_cfg(id)["floor"]) <= floor_no


func open_cost(id: String) -> float:
	return float(shop_cfg(id)["open_cost"])


func upgrade_cost(id: String) -> float:
	var lvl: int = shop_levels[id]
	return c("upgrade_cost_base") * float(shop_cfg(id)["cost_mult"]) * pow(c("upgrade_cost_growth"), lvl - 1)


func recruit_cost() -> float:
	return c("recruit_cost_base") * pow(c("recruit_cost_growth"), recruits) * (0.8 if cleared(4) else 1.0)


func barricade_max_hp() -> float:
	return c("barricade_hp_base") * pow(c("barricade_hp_per_level"), barricade_level - 1) * (1.2 if cleared(2) else 1.0)


func barricade_cost() -> float:
	return c("barricade_cost_base") * pow(c("barricade_cost_growth"), barricade_level - 1)


func gun_cost() -> float:
	return c("gun_cost_base") * pow(c("gun_cost_growth"), gun_level - 1)


func per_shooter_dps() -> float:
	return c("shooter_dps") * pow(c("gun_level_growth"), gun_level - 1) \
		* (1.3 if cleared(3) else 1.0) * (1.0 + 0.1 * hope_level("marksman"))


func shooter_dps() -> float:
	return shooters * per_shooter_dps()


func tap_damage() -> float:
	return max(3.0, per_shooter_dps() * 0.6)


func expedition_cost() -> float:
	return c("expedition_cost_meds") * pow(c("expedition_cost_growth"), expeditions_done)


func expedition_scrap() -> float:
	return c("expedition_scrap_base") * pow(c("wave_reward_growth"), global_wave() - 1) * (1.0 + expeditions_done * 0.1)


func workers_total() -> int:
	var n := 0
	for id in shop_workers:
		n += int(shop_workers[id])
	return n


func idle_survivors() -> int:
	return survivors - shooters - workers_total()


func wave_reward() -> float:
	return c("wave_reward_base") * pow(c("wave_reward_growth"), global_wave() - 1) \
		* (c("boss_reward_mult") if is_boss_wave() else 1.0)


func zombie_dps() -> float:
	return c("zombie_dps_base") * pow(c("zombie_dps_growth"), global_wave() - 1)


func offline_cap() -> float:
	return c("offline_cap_sec") + 3600.0 * hope_level("rest") + (7200.0 if cleared(5) else 0.0)


func hope_on_escape() -> int:
	var waves_cleared := int(c("floor_count") * c("waves_per_floor")) if roof else global_wave() - 1
	return int(floor(waves_cleared / 10.0))


func hope_cost(h: Dictionary) -> int:
	return int(ceil(float(h["cost"]) * pow(float(h["grow"]), hope_level(h["id"]))))


func hope_maxed(h: Dictionary) -> bool:
	return int(h["max"]) > 0 and hope_level(h["id"]) >= int(h["max"])


## 이번 웨이브의 좀비 체력 목록. 마지막 원소가 보스일 수 있다.
func wave_spec() -> Array:
	var n := int(c("zombie_base_count")) + int(wave / 10.0)
	var hp := c("zombie_hp_base") * pow(c("zombie_hp_growth"), global_wave() - 1)
	var list: Array = []
	for i in n:
		list.append(hp)
	if is_boss_wave():
		var mult := c("floor_boss_mult") if wave == int(c("waves_per_floor")) else c("mid_boss_mult")
		list.append(hp * mult)
	return list


# ---------------------------------------------------------------- 행동

func open_shop(id: String) -> bool:
	var cost := open_cost(id)
	if not can_open_floor(id) or shop_levels[id] > 0 or res["scrap"] < cost:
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


## id 가 "roof" 이면 사수, 아니면 매장 일꾼. delta 는 +1 또는 -1.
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


func upgrade_gun() -> bool:
	var cost := gun_cost()
	if res["meds"] < cost:
		return false
	res["meds"] -= cost
	gun_level += 1
	return true


func start_expedition() -> bool:
	var cost := expedition_cost()
	if expedition_left > 0.0 or res["meds"] < cost:
		return false
	res["meds"] -= cost
	expedition_left = c("expedition_sec")
	return true


func buy_hope(id: String) -> bool:
	for h in hope_shop():
		if h["id"] == id:
			var cost := hope_cost(h)
			if hope_maxed(h) or hope_points < cost:
				return false
			hope_points -= cost
			hope_levels[id] = hope_level(id) + 1
			return true
	return false


func escape() -> int:
	if not roof:
		return 0
	var gained := hope_on_escape()
	hope_points += gained
	runs += 1
	best_floor = int(c("floor_count")) + 1
	_new_run()
	save_game()
	structure_changed.emit()
	return gained


## 화면을 탭하면 가장 앞의 좀비에게 피해를 준다. 웨이브 중이 아니면 false.
func tap_attack() -> bool:
	if not wave_active or zombies.is_empty():
		return false
	_damage_front(tap_damage())
	return true


# ---------------------------------------------------------------- 시간 흐름

func _process(delta: float) -> void:
	if cfg.is_empty():
		return
	tick(delta)
	_save_timer += delta
	if _save_timer >= 10.0:
		_save_timer = 0.0
		save_game()


func tick(delta: float) -> void:
	for r in RESOURCES:
		res[r] += rate_of(r) * delta

	if roof:
		pass
	elif wave_active:
		_tick_wave(delta)
	else:
		barricade_hp = min(barricade_max_hp(), barricade_hp + barricade_max_hp() * c("barricade_repair_ratio_per_sec") * delta)
		wave_timer -= delta
		if wave_timer <= 0.0:
			_start_wave()

	if expedition_left > 0.0:
		expedition_left -= delta
		if expedition_left <= 0.0:
			_finish_expedition()


func _start_wave() -> void:
	wave_active = true
	zombies.clear()
	var spec := wave_spec()
	var normal := int(c("zombie_base_count")) + int(wave / 10.0)
	for i in spec.size():
		zombies.append({"x": c("door_distance") + i * ZOMBIE_SPACING, "hp": spec[i], "max_hp": spec[i], "boss": i >= normal})


func _tick_wave(delta: float) -> void:
	var speed_mult := 2.0 if fast() else 1.0
	var speed := c("zombie_speed") * speed_mult
	var zdps := zombie_dps()
	for z in zombies:
		z["x"] = max(0.0, float(z["x"]) - speed * delta)
		if z["x"] <= 0.0:
			barricade_hp -= zdps * (3.0 if z["boss"] else 1.0) * delta

	if shooters > 0 and not zombies.is_empty() and float(_front()["x"]) <= c("door_distance"):
		_damage_front(shooter_dps() * delta * speed_mult)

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


## 웨이브 승리 처리. 층과 옥상 진입도 여기서 한다. 받은 보상을 돌려준다.
func _advance() -> float:
	var reward := wave_reward()
	var boss := is_boss_wave()
	res["food"] += reward
	res["scrap"] += reward
	if wave >= int(c("waves_per_floor")):
		if floor_no >= int(c("floor_count")):
			roof = true
			best_floor = int(c("floor_count")) + 1
			roof_reached.emit()
		else:
			floor_no += 1
			wave = 1
			best_floor = max(best_floor, floor_no)
			floor_reached.emit(floor_no)
		structure_changed.emit()
	else:
		wave += 1
	wave_won.emit(reward, boss)
	return reward


func _end_wave(won: bool) -> void:
	wave_active = false
	zombies.clear()
	wave_timer = c("wave_interval_sec") * (0.5 if fast() else 1.0)
	if won:
		_advance()
	else:
		_lose_wave()
		barricade_hp = barricade_max_hp() * 0.6
		wave_lost.emit()


func _lose_wave() -> void:
	for r in RESOURCES:
		res[r] *= (1.0 - c("wave_loss_ratio"))
	wave = max(1, wave - 1)


func _finish_expedition() -> void:
	expedition_left = 0.0
	var scrap := expedition_scrap()
	res["scrap"] += scrap
	survivors += 1
	expeditions_done += 1
	toast.emit("원정대 귀환! 생존자 +1, 고철 +%s" % fmt(scrap))


# ---------------------------------------------------------------- 오프라인

## 웨이브 결과를 화력과 좀비 강도로 빠르게 판정한다.
func _quick_wave_win() -> bool:
	var hps := wave_spec()
	var total := 0.0
	for hp in hps:
		total += float(hp)
	var dps := shooter_dps()
	if dps <= 0.0:
		return false
	var travel := c("door_distance") / c("zombie_speed")
	var kill := total / dps
	if kill <= travel:
		return true
	var leak := (kill - travel) * zombie_dps() * hps.size() * 0.5
	return leak < barricade_max_hp()


func _simulate_offline(seconds: float) -> Dictionary:
	var gains := {}
	for r in RESOURCES:
		gains[r] = rate_of(r) * seconds
		res[r] += gains[r]
	var won := 0
	var lost := 0
	var t := seconds
	var per := c("wave_interval_sec") * (0.5 if fast() else 1.0) + c("door_distance") / c("zombie_speed")
	while t >= per and not roof and won + lost < 2000:
		t -= per
		if _quick_wave_win():
			var reward := _advance()
			won += 1
			gains["food"] += reward
			gains["scrap"] += reward
		else:
			lost += 1
			_lose_wave()
			break
	if expedition_left > 0.0:
		expedition_left = max(0.01, expedition_left - seconds)
	barricade_hp = barricade_max_hp()
	wave_active = false
	zombies.clear()
	wave_timer = c("wave_interval_sec")
	return {"seconds": seconds, "gains": gains, "won": won, "lost": lost}


# ---------------------------------------------------------------- 저장

func save_game() -> void:
	var data := {
		"version": 2,
		"time": Time.get_unix_time_from_system(),
		"res": res,
		"shop_levels": shop_levels,
		"shop_workers": shop_workers,
		"survivors": survivors,
		"shooters": shooters,
		"recruits": recruits,
		"barricade_level": barricade_level,
		"barricade_hp": barricade_hp,
		"gun_level": gun_level,
		"floor_no": floor_no,
		"wave": wave,
		"roof": roof,
		"wave_timer": wave_timer,
		"expedition_left": expedition_left,
		"expeditions_done": expeditions_done,
		"hope_points": hope_points,
		"hope_levels": hope_levels,
		"best_floor": best_floor,
		"runs": runs,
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
	hope_points = int(d.get("hope_points", 0))
	hope_levels = d.get("hope_levels", {})
	best_floor = int(d.get("best_floor", 1))
	runs = int(d.get("runs", 0))
	_new_run()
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
	gun_level = int(d.get("gun_level", 1))
	floor_no = int(d.get("floor_no", 1))
	wave = int(d.get("wave", 1))
	roof = bool(d.get("roof", false))
	barricade_hp = float(d.get("barricade_hp", barricade_max_hp()))
	wave_timer = float(d.get("wave_timer", c("wave_interval_sec")))
	expedition_left = float(d.get("expedition_left", 0.0))
	expeditions_done = int(d.get("expeditions_done", 0))

	var saved_time := float(d.get("time", Time.get_unix_time_from_system()))
	var elapsed: float = clamp(Time.get_unix_time_from_system() - saved_time, 0.0, offline_cap())
	if elapsed >= c("offline_min_sec"):
		pending_offline = _simulate_offline(elapsed)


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


## 작은 생산량은 소수 한 자리까지
static func fmt_rate(n: float) -> String:
	if n < 10.0:
		return "%.1f" % n
	return fmt(n)
