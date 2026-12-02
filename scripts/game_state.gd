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
signal expedition_returned(place_name: String, results: Array)
signal event_triggered(event_id: String)

const SAVE_PATH := "user://save_v3.json"
const CONFIG_PATH := "res://data/balance.json"
const RESOURCES := ["food", "scrap", "meds"]
const RESOURCE_NAMES := {"food": "식량", "scrap": "고철", "meds": "약품"}
const ZOMBIE_SPACING := 26.0

## 랜덤 이벤트. 선택지 a, b 의 결과는 answer_event() 에서 처리한다.
const EVENTS := [
	{"id": "radio", "title": "무전: 구조 요청", "a": "받아들인다", "b": "거절한다"},
	{"id": "blackout", "title": "정전", "a": "발전기 수리", "b": "그냥 버틴다"},
	{"id": "supply", "title": "보급품 낙하", "a": "받으러 간다", "b": "무시한다"},
]

var cfg: Dictionary = {}

# ---- 회차 상태 (탈출하면 초기화)
var res: Dictionary = {}
var shop_levels: Dictionary = {}   # id -> 레벨, 0이면 닫힘
## 생존자 목록. {"id", "name", "job", "trait", "at", "hurt"}
## at: "idle"(대기), "roof"(사수), "repair"(바리케이드 수리), 매장 id, "exp"(원정 중)
var people: Array = []
var next_person_id: int = 1
var recruits: int = 0
var barricade_level: int = 1
var barricade_hp: float = 0.0
var gun_level: int = 1
var floor_no: int = 1              # 지금 방어 중인 층 (1~5)
var wave: int = 1                  # 그 층에서의 웨이브 번호 (1~100)
var roof: bool = false             # 옥상 도달 여부
var wave_timer: float = 0.0
var wave_active: bool = false
var zombies: Array = []            # {"x": 계단 입구까지 거리, "hp", "max_hp", "type"}
var expedition: Dictionary = {}    # 비어 있으면 원정 없음. {"left", "place", "pid"}
var expeditions_done: int = 0
var extra_zombies: int = 0         # 무전 이벤트로 다음 웨이브에 추가되는 좀비
var fire_cd: float = 0.0
var shutter_cd: float = 0.0
var shutter_left: float = 0.0
var blackout_left: float = 0.0
var dps_malus_left: float = 0.0
var event_timer: float = 0.0

# ---- 영구 상태 (탈출해도 유지)
var hope_points: int = 0
var hope_levels: Dictionary = {}
var best_floor: int = 1
var runs: int = 0

var pending_offline: Dictionary = {}
var paused: bool = false           # 이벤트 창이 떠 있는 동안 멈춤
var _save_timer: float = 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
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


func places() -> Array:
	return cfg["places"]


func job_cfg(job: String) -> Dictionary:
	return cfg["jobs"][job]


func trait_cfg(t: String) -> Dictionary:
	return cfg["traits"][t]


func zombie_cfg(t: String) -> Dictionary:
	return cfg["zombies"][t]


func shop_cfg(id: String) -> Dictionary:
	for s in shops():
		if s["id"] == id:
			return s
	return {}


func place_cfg(id: String) -> Dictionary:
	for p in places():
		if p["id"] == id:
			return p
	return {}


func _new_run() -> void:
	res = {"food": 0.0, "scrap": 0.0, "meds": 0.0}
	shop_levels.clear()
	for s in shops():
		shop_levels[s["id"]] = 1 if float(s["open_cost"]) <= 0.0 else 0
	people.clear()
	next_person_id = 1
	var a := make_person("gunner")
	a["at"] = "roof"
	a["trait"] = "none"
	var b := make_person("cook")
	b["at"] = "mart"
	if b["trait"] == "coward":
		b["trait"] = "none"
	people.append(a)
	people.append(b)
	for i in hope_level("friends"):
		people.append(make_person())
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
	expedition = {}
	expeditions_done = 0
	extra_zombies = 0
	fire_cd = 0.0
	shutter_cd = 0.0
	shutter_left = 0.0
	blackout_left = 0.0
	dps_malus_left = 0.0
	event_timer = c("event_min_sec")


# ---------------------------------------------------------------- 생존자

## 직업을 비우면 무작위. 특성은 절반 확률로 없음.
func make_person(job: String = "") -> Dictionary:
	var jobs: Array = cfg["jobs"].keys()
	var traits: Array = cfg["traits"].keys()
	if job == "":
		job = jobs[_rng.randi() % jobs.size()]
	var t := "none"
	if _rng.randf() >= 0.5:
		t = traits[1 + _rng.randi() % (traits.size() - 1)]
	if job == "gunner" and t == "coward":
		t = "none"
	var id := next_person_id
	next_person_id += 1
	var names: Array = cfg["names"]
	var person_name: String = names[(id * 7 + _rng.randi() % names.size()) % names.size()]
	return {"id": id, "name": person_name, "job": job, "trait": t, "at": "idle", "hurt": 0.0}


func person(id: int) -> Dictionary:
	for p in people:
		if int(p["id"]) == id:
			return p
	return {}


func able(p: Dictionary) -> bool:
	return float(p["hurt"]) <= 0.0 and p["at"] != "exp"


## 그 자리에서 일할 수 있는 생존자 목록 (부상자 제외)
func at(where: String) -> Array:
	var out: Array = []
	for p in people:
		if p["at"] == where and able(p):
			out.append(p)
	return out


func idle_list() -> Array:
	return at("idle")


func idle_count() -> int:
	return idle_list().size()


func shooters() -> Array:
	return at("roof")


func person_label(p: Dictionary) -> String:
	var text: String = "%s (%s" % [p["name"], job_cfg(p["job"])["name"]]
	if p["trait"] != "none":
		text += ", " + str(trait_cfg(p["trait"])["name"])
	return text + ")"


func person_detail(p: Dictionary) -> String:
	if p["at"] == "exp":
		return "원정 중"
	if float(p["hurt"]) > 0.0:
		return "부상 %d초" % ceili(float(p["hurt"]))
	var text: String = job_cfg(p["job"])["desc"]
	if p["trait"] != "none":
		text += " · " + str(trait_cfg(p["trait"])["desc"])
	return text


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


func can_fire() -> bool:
	return floor_no >= 3 or roof


func can_shutter() -> bool:
	return floor_no >= 5 or roof


func resource_mult(resource: String) -> float:
	var m := 1.0 + 0.1 * hope_level("instinct")
	if cleared(1) and (resource == "food" or resource == "scrap"):
		m *= 1.25
	if cleared(2) and resource == "meds":
		m *= 1.25
	if blackout_left > 0.0:
		m *= 0.5
	return m


func worker_bonus() -> float:
	return c("survivor_bonus") + (0.1 if cleared(4) else 0.0)


## 직업이 매장 자원과 맞으면 보너스 2배, 부지런함은 +10%p
func person_bonus(p: Dictionary, s: Dictionary) -> float:
	var b := worker_bonus() * (2.0 if job_cfg(p["job"])["resource"] == s["resource"] else 1.0)
	if p["trait"] == "diligent":
		b += 0.1
	return b


func workers_at(id: String) -> int:
	return at(id).size()


func shop_rate(id: String) -> float:
	var lvl: int = shop_levels[id]
	if lvl <= 0:
		return 0.0
	var s := shop_cfg(id)
	var bonus := 0.0
	for p in at(id):
		bonus += person_bonus(p, s)
	return float(s["base_rate"]) * lvl * pow(c("rate_growth_per_level"), lvl - 1) \
		* (1.0 + bonus) * resource_mult(s["resource"])


func rate_of(resource: String) -> float:
	var total := 0.0
	for s in shops():
		if s["resource"] == resource:
			total += shop_rate(s["id"])
	return total


## 손재주 1명당 강화 비용 -3%, 최대 5명
func handy_mult() -> float:
	var n := 0
	for p in people:
		if p["trait"] == "handy":
			n += 1
	return 1.0 - 0.03 * min(5, n)


## 수리 담당 인원. 정비공은 2명 몫
func repair_power() -> float:
	var n := 0.0
	for p in at("repair"):
		n += 2.0 if p["job"] == "mech" else 1.0
	return n


## 쉬는 시간 수리 속도 배수
func repair_mult() -> float:
	return 1.0 + c("repair_crew_idle_bonus") * repair_power()


## 웨이브 중 초당 수리량
func wave_repair() -> float:
	return barricade_max_hp() * c("repair_crew_wave_ratio") * repair_power()


func can_open_floor(id: String) -> bool:
	return int(shop_cfg(id)["floor"]) <= floor_no


func open_cost(id: String) -> float:
	return float(shop_cfg(id)["open_cost"])


## 강화 n번을 한 번에 살 때의 비용 합계 (1배, 10배, 100배 강화)
func upgrade_cost(id: String, n: int = 1) -> float:
	var lvl: int = shop_levels[id]
	var base := c("upgrade_cost_base") * float(shop_cfg(id)["cost_mult"]) * handy_mult()
	return _sum_cost(base, c("upgrade_cost_growth"), lvl, n)


## base × growth^(레벨-1) 을 지금 레벨부터 n번 더한다
func _sum_cost(base: float, growth: float, lvl: int, n: int) -> float:
	var total := 0.0
	for k in n:
		total += base * pow(growth, lvl + k - 1)
	return total


func recruit_cost() -> float:
	return c("recruit_cost_base") * pow(c("recruit_cost_growth"), recruits) * (0.8 if cleared(4) else 1.0)


func barricade_max_hp() -> float:
	return c("barricade_hp_base") * pow(c("barricade_hp_per_level"), barricade_level - 1) * (1.2 if cleared(2) else 1.0)


func barricade_cost(n: int = 1) -> float:
	return _sum_cost(c("barricade_cost_base") * handy_mult(), c("barricade_cost_growth"), barricade_level, n)


func gun_cost(n: int = 1) -> float:
	return _sum_cost(c("gun_cost_base") * handy_mult(), c("gun_cost_growth"), gun_level, n)


func per_shooter_dps() -> float:
	return c("shooter_dps") * pow(c("gun_level_growth"), gun_level - 1) \
		* (1.3 if cleared(3) else 1.0) * (1.0 + 0.1 * hope_level("marksman"))


## 사수 직업은 2배, 명사수 특성은 1.5배
func shooter_power(p: Dictionary) -> float:
	return (2.0 if p["job"] == "gunner" else 1.0) * (1.5 if p["trait"] == "sharp" else 1.0)


func shooter_dps() -> float:
	var power := 0.0
	for p in shooters():
		power += shooter_power(p)
	return power * per_shooter_dps() * (0.8 if dps_malus_left > 0.0 else 1.0)


func tap_damage() -> float:
	return max(3.0, per_shooter_dps() * 0.6)


func expedition_cost(place: Dictionary) -> float:
	return c("expedition_cost_meds") * pow(c("expedition_cost_growth"), expeditions_done) * float(place["cost_mult"])


func expedition_scrap() -> float:
	return c("expedition_scrap_base") * pow(c("wave_reward_growth"), global_wave() - 1) * (1.0 + expeditions_done * 0.1)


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


## 최대 레벨이 있으면 남은 만큼만 산다
func hope_count(h: Dictionary, n: int = 1) -> int:
	if int(h["max"]) > 0:
		return clampi(int(h["max"]) - hope_level(h["id"]), 0, n)
	return n


func hope_cost(h: Dictionary, n: int = 1) -> int:
	var total := 0
	for k in hope_count(h, n):
		total += int(ceil(float(h["cost"]) * pow(float(h["grow"]), hope_level(h["id"]) + k)))
	return total


func hope_maxed(h: Dictionary) -> bool:
	return int(h["max"]) > 0 and hope_level(h["id"]) >= int(h["max"])


## 이번 웨이브의 좀비 목록 [{"type", "hp"}]. 층이 오를수록 러너, 덩치, 비명꾼이 섞인다.
func wave_spec() -> Array:
	var n := int(c("zombie_base_count")) + int(wave / 10.0) + extra_zombies
	var hp := c("zombie_hp_base") * pow(c("zombie_hp_growth"), global_wave() - 1)
	var g := global_wave()
	var unlock: Dictionary = cfg["zombie_unlock_wave"]
	var list: Array = []
	for i in n:
		var t := "n"
		if g >= int(unlock["s"]) and i % 5 == 4:
			t = "s"
		elif g >= int(unlock["b"]) and i % 4 == 3:
			t = "b"
		elif g >= int(unlock["r"]) and i % 3 == 2:
			t = "r"
		list.append({"type": t, "hp": hp * float(zombie_cfg(t)["hp"])})
	if is_boss_wave():
		var mult := c("floor_boss_mult") if wave == int(c("waves_per_floor")) else c("mid_boss_mult")
		list.append({"type": "boss", "hp": hp * mult})
	return list


## "일반 2 · 러너 1" 같은 다음 웨이브 요약
func wave_summary() -> String:
	var counts := {}
	for z in wave_spec():
		counts[z["type"]] = int(counts.get(z["type"], 0)) + 1
	var parts: Array = []
	for t in cfg["zombies"].keys():
		if counts.has(t):
			parts.append("%s %d" % [zombie_cfg(t)["name"], counts[t]])
	return " · ".join(parts)


func blackout_cost() -> float:
	return max(30.0, rate_of("scrap") * 40.0)


# ---------------------------------------------------------------- 행동

func open_shop(id: String) -> bool:
	var cost := open_cost(id)
	if not can_open_floor(id) or shop_levels[id] > 0 or res["scrap"] < cost:
		return false
	res["scrap"] -= cost
	shop_levels[id] = 1
	structure_changed.emit()
	return true


func upgrade_shop(id: String, n: int = 1) -> bool:
	var cost := upgrade_cost(id, n)
	if shop_levels[id] <= 0 or res["scrap"] < cost:
		return false
	res["scrap"] -= cost
	shop_levels[id] += n
	return true


## 모집한 생존자를 돌려준다. 실패하면 빈 Dictionary.
func recruit() -> Dictionary:
	var cost := recruit_cost()
	if res["food"] < cost:
		return {}
	res["food"] -= cost
	recruits += 1
	var p := make_person()
	people.append(p)
	structure_changed.emit()
	return p


## where: "idle", "roof", "repair", 매장 id. 겁쟁이는 사수가 될 수 없다.
func assign(pid: int, where: String) -> bool:
	var p := person(pid)
	if p.is_empty() or p["at"] == "exp":
		return false
	if where == "roof" and p["trait"] == "coward":
		return false
	if where != "idle" and where != "roof" and where != "repair" and int(shop_levels.get(where, 0)) <= 0:
		return false
	p["at"] = where
	return true


func upgrade_barricade(n: int = 1) -> bool:
	var cost := barricade_cost(n)
	if res["scrap"] < cost:
		return false
	res["scrap"] -= cost
	barricade_level += n
	barricade_hp = barricade_max_hp()
	return true


func upgrade_gun(n: int = 1) -> bool:
	var cost := gun_cost(n)
	if res["meds"] < cost:
		return false
	res["meds"] -= cost
	gun_level += n
	return true


## 대기 중인 생존자 1명을 보낸다. 행운아, 의무병이 먼저 간다. 보낸 사람을 돌려준다.
func start_expedition(place_id: String) -> Dictionary:
	var place := place_cfg(place_id)
	var cost := expedition_cost(place)
	if not expedition.is_empty() or res["meds"] < cost:
		return {}
	var cand := idle_list()
	if cand.is_empty():
		return {}
	var pick: Dictionary = cand[0]
	for p in cand:
		if p["job"] == "medic":
			pick = p
			break
	for p in cand:
		if p["trait"] == "lucky":
			pick = p
			break
	res["meds"] -= cost
	pick["at"] = "exp"
	expedition = {"left": c("expedition_sec"), "place": place_id, "pid": int(pick["id"])}
	return pick


func expedition_idle_ok(place: Dictionary) -> bool:
	return expedition.is_empty() and idle_count() > 0 and res["meds"] >= expedition_cost(place)


## 화염병: 모든 좀비에게 큰 피해 (3층부터)
func use_fire() -> bool:
	if not can_fire() or fire_cd > 0.0 or not wave_active or zombies.is_empty():
		return false
	var dmg := shooter_dps() * 6.0 + tap_damage() * 5.0
	var alive: Array = []
	for z in zombies:
		z["hp"] = float(z["hp"]) - dmg
		if float(z["hp"]) > 0.0:
			alive.append(z)
	zombies = alive
	fire_cd = c("fire_cooldown_sec")
	return true


## 셔터: 잠깐 동안 바리케이드가 피해를 받지 않는다 (5층부터)
func use_shutter() -> bool:
	if not can_shutter() or shutter_cd > 0.0 or not wave_active:
		return false
	shutter_left = c("shutter_sec")
	shutter_cd = c("shutter_cooldown_sec")
	return true


func buy_hope(id: String, n: int = 1) -> bool:
	for h in hope_shop():
		if h["id"] == id:
			var k := hope_count(h, n)
			var cost := hope_cost(h, n)
			if k <= 0 or hope_points < cost:
				return false
			hope_points -= cost
			hope_levels[id] = hope_level(id) + k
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


# ---------------------------------------------------------------- 이벤트

func event_cfg(id: String) -> Dictionary:
	for e in EVENTS:
		if e["id"] == id:
			return e
	return {}


func event_text(id: String) -> String:
	match id:
		"radio":
			return "근처 상가에 갇힌 2명이 도움을 청합니다.\n받아들이면 다음 웨이브에 좀비가 3마리 더 따라옵니다."
		"blackout":
			return "몰 전기가 나갔습니다. 30초 동안 생산이 절반이 됩니다.\n고철 %s으로 발전기를 바로 고칠 수 있어요." % fmt(blackout_cost())
		"supply":
			return "헬기가 옥상에 보급품을 떨어뜨렸습니다.\n받으러 가면 30초 동안 화력이 20% 줄어요."
	return ""


## 선택 결과를 적용하고 알림 문구를 돌려준다. choice 는 "a" 또는 "b".
func answer_event(id: String, choice: String) -> String:
	paused = false
	var result := ""
	match id:
		"radio":
			if choice == "a":
				people.append(make_person())
				people.append(make_person())
				extra_zombies = 3
				result = "생존자 +2"
			else:
				result = "무전을 끊었다"
		"blackout":
			if choice == "a" and res["scrap"] >= blackout_cost():
				res["scrap"] -= blackout_cost()
				result = "전기가 돌아왔다"
			elif choice == "a":
				blackout_left = 30.0
				result = "고철이 모자라 수리 실패"
			else:
				blackout_left = 30.0
				result = "30초 동안 생산 절반"
		"supply":
			if choice == "a":
				for r in RESOURCES:
					res[r] += max(20.0, rate_of(r) * 120.0)
				dps_malus_left = 30.0
				result = "식량·고철·약품 2분치 획득"
			else:
				result = "보급품을 포기했다"
	structure_changed.emit()
	return result


# ---------------------------------------------------------------- 시간 흐름

func _process(delta: float) -> void:
	if cfg.is_empty() or paused:
		return
	tick(delta)
	_save_timer += delta
	if _save_timer >= 10.0:
		_save_timer = 0.0
		save_game()


func tick(delta: float) -> void:
	for r in RESOURCES:
		res[r] += rate_of(r) * delta
	for p in people:
		if float(p["hurt"]) > 0.0:
			p["hurt"] = max(0.0, float(p["hurt"]) - delta)
	fire_cd = max(0.0, fire_cd - delta)
	shutter_cd = max(0.0, shutter_cd - delta)
	blackout_left = max(0.0, blackout_left - delta)
	dps_malus_left = max(0.0, dps_malus_left - delta)

	if roof:
		pass
	elif wave_active:
		_tick_wave(delta)
	else:
		barricade_hp = min(barricade_max_hp(), barricade_hp + barricade_max_hp() * c("barricade_repair_ratio_per_sec") * repair_mult() * delta)
		wave_timer -= delta
		if wave_timer <= 0.0:
			_start_wave()
		event_timer -= delta
		if event_timer <= 0.0:
			event_timer = _rng.randf_range(c("event_min_sec"), c("event_max_sec"))
			paused = true
			event_triggered.emit(EVENTS[_rng.randi() % EVENTS.size()]["id"])

	if not expedition.is_empty():
		expedition["left"] = float(expedition["left"]) - delta
		if float(expedition["left"]) <= 0.0:
			_finish_expedition()


func _start_wave() -> void:
	wave_active = true
	zombies.clear()
	var spec := wave_spec()
	for i in spec.size():
		var hp: float = spec[i]["hp"]
		zombies.append({"x": c("door_distance") + i * ZOMBIE_SPACING, "hp": hp, "max_hp": hp, "type": spec[i]["type"]})
	extra_zombies = 0


func screamer_alive() -> bool:
	for z in zombies:
		if z["type"] == "s":
			return true
	return false


func _tick_wave(delta: float) -> void:
	var speed_mult := 2.0 if fast() else 1.0
	var scream := 1.5 if screamer_alive() else 1.0
	var zdps := zombie_dps()
	shutter_left = max(0.0, shutter_left - delta)
	for z in zombies:
		var zc := zombie_cfg(z["type"])
		z["x"] = max(0.0, float(z["x"]) - c("zombie_speed") * float(zc["speed"]) * scream * speed_mult * delta)
		if z["x"] <= 0.0 and shutter_left <= 0.0:
			barricade_hp -= zdps * float(zc["dmg"]) * delta

	if not zombies.is_empty() and float(_front()["x"]) <= c("door_distance"):
		_damage_front(shooter_dps() * delta * speed_mult)
	barricade_hp = min(barricade_max_hp(), barricade_hp + wave_repair() * delta * speed_mult)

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
	shutter_left = 0.0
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
	var e := expedition
	expedition = {}
	expeditions_done += 1
	var p := person(int(e["pid"]))
	var place := place_cfg(e["place"])
	var luck := 1.3 if (not p.is_empty() and p["trait"] == "lucky") else 1.0
	var base := expedition_scrap() * luck
	var out: Array = []
	match String(e["place"]):
		"gas":
			res["scrap"] += base * 1.5
			out.append("고철 +" + fmt(base * 1.5))
			if _rng.randf() < 0.3:
				people.append(make_person())
				out.append("생존자 +1")
		"hospital":
			res["meds"] += base * 0.4
			out.append("약품 +" + fmt(base * 0.4))
			if _rng.randf() < 0.6:
				people.append(make_person("medic"))
				out.append("의무병 합류")
		"police":
			res["scrap"] += base * 0.5
			people.append(make_person("gunner"))
			out.append("사수 합류")
			if _rng.randf() < 0.25:
				gun_level += 1
				out.append("무기 Lv +1")
	if not p.is_empty():
		p["at"] = "idle"
		var risk := float(place["risk"]) * (0.5 if p["job"] == "medic" else 1.0)
		if _rng.randf() < risk:
			p["hurt"] = c("hurt_sec")
			out.append(str(p["name"]) + " 부상")
	structure_changed.emit()
	expedition_returned.emit(place["name"], out)


# ---------------------------------------------------------------- 오프라인

## 웨이브 결과를 화력과 좀비 강도로 빠르게 판정한다.
func _quick_wave_win() -> bool:
	var spec := wave_spec()
	var total := 0.0
	var dmg := 0.0
	for z in spec:
		total += float(z["hp"])
		dmg += float(zombie_cfg(z["type"])["dmg"])
	var dps := shooter_dps()
	if dps <= 0.0:
		return false
	var travel := c("door_distance") / c("zombie_speed")
	var kill := total / dps
	if kill <= travel:
		return true
	var leak: float = max(0.0, dmg * zombie_dps() * 0.5 - wave_repair())
	return (kill - travel) * leak < barricade_max_hp()


func _simulate_offline(seconds: float) -> Dictionary:
	var gains := {}
	for r in RESOURCES:
		gains[r] = rate_of(r) * seconds
		res[r] += gains[r]
	for p in people:
		p["hurt"] = max(0.0, float(p["hurt"]) - seconds)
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
	if not expedition.is_empty():
		expedition["left"] = max(0.01, float(expedition["left"]) - seconds)
	barricade_hp = barricade_max_hp()
	wave_active = false
	zombies.clear()
	wave_timer = c("wave_interval_sec")
	fire_cd = 0.0
	shutter_cd = 0.0
	shutter_left = 0.0
	blackout_left = 0.0
	dps_malus_left = 0.0
	extra_zombies = 0
	return {"seconds": seconds, "gains": gains, "won": won, "lost": lost}


# ---------------------------------------------------------------- 저장

func save_game() -> void:
	var data := {
		"version": 3,
		"time": Time.get_unix_time_from_system(),
		"res": res,
		"shop_levels": shop_levels,
		"people": people,
		"next_person_id": next_person_id,
		"recruits": recruits,
		"barricade_level": barricade_level,
		"barricade_hp": barricade_hp,
		"gun_level": gun_level,
		"floor_no": floor_no,
		"wave": wave,
		"roof": roof,
		"wave_timer": wave_timer,
		"expedition": expedition,
		"expeditions_done": expeditions_done,
		"event_timer": event_timer,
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
	for id in shop_levels.keys():
		shop_levels[id] = int(levels.get(id, shop_levels[id]))
	var saved_people: Array = d.get("people", [])
	if not saved_people.is_empty():
		people.clear()
		for sp in saved_people:
			# JSON 은 숫자를 float 으로 읽으므로 id 를 int 로 되돌린다
			var p: Dictionary = sp
			p["id"] = int(p["id"])
			p["hurt"] = float(p.get("hurt", 0.0))
			people.append(p)
	next_person_id = int(d.get("next_person_id", people.size() + 1))
	recruits = int(d.get("recruits", 0))
	barricade_level = int(d.get("barricade_level", 1))
	gun_level = int(d.get("gun_level", 1))
	floor_no = int(d.get("floor_no", 1))
	wave = int(d.get("wave", 1))
	roof = bool(d.get("roof", false))
	barricade_hp = float(d.get("barricade_hp", barricade_max_hp()))
	wave_timer = float(d.get("wave_timer", c("wave_interval_sec")))
	expedition = d.get("expedition", {})
	expeditions_done = int(d.get("expeditions_done", 0))
	event_timer = float(d.get("event_timer", c("event_min_sec")))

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
