extends Control
## 메인 화면: 위에는 자원과 웨이브, 가운데는 몰 단면도, 아래는 탭 메뉴.
## UI는 코드로 만든다. 디자인이 정해지면 씬(.tscn)으로 옮긴다.

const MallView := preload("res://scripts/mall_view.gd")

const TABS := [
	["shops", "매장"],
	["survivors", "생존자"],
	["defense", "방어"],
	["expedition", "원정"],
	["floors", "층"],
	["hope", "희망"],
]

var _res_label: Label
var _wave_label: Label
var _panel: VBoxContainer
var _toast: Label
var _toast_left: float = 0.0
var _tab: String = "shops"
var _updaters: Array[Callable] = []
var _fire_btn: Button
var _bulk: int = 1
var _mall: Control                 # 강화 배수: 1, 10, 100
var _shutter_btn: Button


func _ready() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.08, 0.08, 0.1)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	var root := VBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 4)
	add_child(root)

	var top := VBoxContainer.new()
	top.add_theme_constant_override("separation", 0)
	root.add_child(top)
	_res_label = Label.new()
	_res_label.add_theme_font_size_override("font_size", 18)
	top.add_child(_res_label)
	_wave_label = Label.new()
	top.add_child(_wave_label)

	_mall = MallView.new()
	_mall.custom_minimum_size = Vector2(540, 288)
	_mall.clip_contents = true
	root.add_child(_mall)

	var skills := HBoxContainer.new()
	root.add_child(skills)
	_fire_btn = _skill_button(skills, _on_fire)
	_shutter_btn = _skill_button(skills, _on_shutter)

	var tabs := HBoxContainer.new()
	root.add_child(tabs)
	for t in TABS:
		var b := Button.new()
		b.text = t[1]
		b.custom_minimum_size = Vector2(0, 52)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(_set_tab.bind(t[0]))
		tabs.add_child(b)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)
	_panel = VBoxContainer.new()
	_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_panel.add_theme_constant_override("separation", 6)
	scroll.add_child(_panel)

	_toast = Label.new()
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.position = Vector2(0, 440)
	_toast.size = Vector2(540, 30)
	_toast.add_theme_color_override("font_color", Color(1, 0.85, 0.4))
	_toast.add_theme_color_override("font_outline_color", Color.BLACK)
	_toast.add_theme_constant_override("outline_size", 6)
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_toast)

	GameState.structure_changed.connect(_rebuild)
	GameState.wave_won.connect(_on_wave_won)
	GameState.wave_lost.connect(_on_wave_lost)
	GameState.floor_reached.connect(_on_floor_reached)
	GameState.roof_reached.connect(_on_roof_reached)
	GameState.toast.connect(_show_toast)
	GameState.expedition_returned.connect(_on_expedition_returned)
	GameState.event_triggered.connect(_on_event)
	_rebuild()

	if not GameState.pending_offline.is_empty():
		_show_offline.call_deferred(GameState.pending_offline)
		GameState.pending_offline = {}


func _process(delta: float) -> void:
	var r := GameState.res
	_res_label.text = "식량 %s (+%s/초)   고철 %s (+%s/초)   약품 %s (+%s/초)" % [
		GameState.fmt(r["food"]), GameState.fmt_rate(GameState.rate_of("food")),
		GameState.fmt(r["scrap"]), GameState.fmt_rate(GameState.rate_of("scrap")),
		GameState.fmt(r["meds"]), GameState.fmt_rate(GameState.rate_of("meds")),
	]
	var gs := GameState
	if gs.roof:
		_wave_label.text = "옥상 도달 · 층 탭에서 탈출할 수 있어요"
	else:
		var state := "좀비 %d" % gs.zombies.size() if gs.wave_active else "%d초 후" % ceili(gs.wave_timer)
		_wave_label.text = "%d층 · 웨이브 %d/%d · %s%s%s" % [gs.floor_no, gs.wave, int(gs.c("waves_per_floor")), state,
			" · 2배속" if gs.fast() else "", " · 정전" if gs.blackout_left > 0.0 else ""]
	_update_skill(_fire_btn, "화염병", gs.can_fire(), gs.fire_cd)
	_update_skill(_shutter_btn, "셔터", gs.can_shutter(), gs.shutter_cd)

	for u in _updaters:
		u.call()

	if _toast_left > 0.0:
		_toast_left -= delta
		_toast.visible = _toast_left > 0.0


func _set_tab(tab: String) -> void:
	_tab = tab
	_rebuild()


func _rebuild() -> void:
	for child in _panel.get_children():
		child.queue_free()
	_updaters.clear()
	if _tab in ["shops", "defense", "hope"]:
		_bulk_bar()
	match _tab:
		"shops":
			_build_shops()
		"survivors":
			_build_survivors()
		"defense":
			_build_defense()
		"expedition":
			_build_expedition()
		"floors":
			_build_floors()
		"hope":
			_build_hope()


# ---------------------------------------------------------------- 탭별 화면

func _build_shops() -> void:
	for f in GameState.floors():
		var n: int = int(f["n"])
		if n > GameState.floor_no:
			continue
		_heading(f["name"])
		for s in GameState.shops():
			if int(s["floor"]) != n:
				continue
			_shop_row(s)


func _shop_row(s: Dictionary) -> void:
	var id: String = s["id"]
	var shop_name: String = s["name"]
	var res_name: String = GameState.RESOURCE_NAMES[s["resource"]]
	if GameState.shop_levels[id] <= 0:
		_row(
			func() -> String: return "%s (닫힘)\n%s 생산" % [shop_name, res_name],
			func() -> String: return "열기\n고철 %s" % GameState.fmt(GameState.open_cost(id)),
			func() -> bool: return GameState.res["scrap"] >= GameState.open_cost(id),
			func() -> void: GameState.open_shop(id)
		)
	else:
		_row(
			func() -> String: return "%s Lv.%d\n%s %s/초 · 일꾼 %d명" % [
				shop_name, GameState.shop_levels[id], res_name,
				GameState.fmt_rate(GameState.shop_rate(id)), GameState.workers_at(id)],
			func() -> String: return _up_label(GameState.upgrade_cost(id, _bulk), "고철", _bulk),
			func() -> bool: return GameState.res["scrap"] >= GameState.upgrade_cost(id, _bulk),
			func() -> void: GameState.upgrade_shop(id, _bulk)
		)


func _build_survivors() -> void:
	_info(func() -> String: return "생존자 %d명 · 대기 %d명 · 사수 %d명\n사수, 바리케이드 수리, 매장 일꾼으로 나눠 배치해요. 직업이 맞는 매장에 두면 보너스 2배" % [
		GameState.people.size(), GameState.idle_count(), GameState.shooters().size()])
	_row(
		func() -> String: return "생존자 모집\n직업과 특성은 무작위",
		func() -> String: return "모집\n식량 %s" % GameState.fmt(GameState.recruit_cost()),
		func() -> bool: return GameState.res["food"] >= GameState.recruit_cost(),
		_on_recruit
	)
	# 위치별로 나눠 보여준다
	_person_group("대기", GameState.at("idle"), Callable())
	_person_group("사수 · 바리케이드 뒤", GameState.shooters(), _shooter_note)
	_person_group("바리케이드 수리", GameState.at("repair"), _repair_note)
	for s in GameState.shops():
		if GameState.shop_levels[s["id"]] > 0:
			var list := GameState.at(s["id"])
			if not list.is_empty():
				_person_group("매장 · " + str(s["name"]), list, Callable())
	var away: Array = []
	for p in GameState.people:
		if not GameState.able(p):
			away.append(p)
	_person_group("원정 · 부상", away, Callable())


func _person_group(title: String, list: Array, note: Callable) -> void:
	if list.is_empty() and not note.is_valid():
		return
	_heading("%s %d명" % [title, list.size()])
	if note.is_valid():
		_info(note)
	for p in list:
		_person_row(p)


func _shooter_note() -> String:
	return "총 화력 초당 %s · 사수 직업 2배, 명사수 1.5배" % GameState.fmt_rate(GameState.shooter_dps())


func _repair_note() -> String:
	return "웨이브 중 초당 %s 수리 · 쉬는 시간 수리 속도 +%d%%\n정비공은 2명 몫" % [
		GameState.fmt_rate(GameState.wave_repair()), int(round((GameState.repair_mult() - 1.0) * 100))]


func _on_recruit() -> void:
	var p := GameState.recruit()
	if not p.is_empty():
		_show_toast(GameState.person_label(p) + " 합류")


func _build_defense() -> void:
	_row(
		func() -> String: return "바리케이드 Lv.%d\n내구도 %s / %s · 수리 담당 %d명" % [
			GameState.barricade_level, GameState.fmt(max(0.0, GameState.barricade_hp)), GameState.fmt(GameState.barricade_max_hp()),
			GameState.at("repair").size()],
		func() -> String: return _up_label(GameState.barricade_cost(_bulk), "고철", _bulk),
		func() -> bool: return GameState.res["scrap"] >= GameState.barricade_cost(_bulk),
		func() -> void: GameState.upgrade_barricade(_bulk)
	)
	_row(
		func() -> String: return "사수 무기 Lv.%d\n사수 1명당 초당 %s" % [
			GameState.gun_level, GameState.fmt_rate(GameState.per_shooter_dps())],
		func() -> String: return _up_label(GameState.gun_cost(_bulk), "약품", _bulk),
		func() -> bool: return GameState.res["meds"] >= GameState.gun_cost(_bulk),
		func() -> void: GameState.upgrade_gun(_bulk)
	)
	_info(func() -> String: return "총 화력 초당 %s · 탭 한 번에 %s\n10웨이브마다 중간 보스, 100번째 웨이브는 층 보스\n뚫리면 자원 %d%%를 잃고 한 웨이브 후퇴" % [
		GameState.fmt_rate(GameState.shooter_dps()), GameState.fmt_rate(GameState.tap_damage()),
		int(GameState.c("wave_loss_ratio") * 100)])
	_info(func() -> String: return "다음 웨이브: " + GameState.wave_summary())
	_info(func() -> String: return "러너: 빠르지만 약함 · 덩치: 느리고 단단함, 바리케이드 피해 2배\n비명꾼: 살아 있는 동안 모든 좀비 속도 +50%\n화염병(3층부터): 모든 좀비에게 큰 피해 · 셔터(5층부터): 10초 무적")


func _build_expedition() -> void:
	_info(_expedition_info)
	for pl in GameState.places():
		var place: Dictionary = pl
		var id: String = place["id"]
		_row(
			func() -> String: return "%s · 부상 위험 %d%%\n얻는 것: %s" % [place["name"], int(round(float(place["risk"]) * 100)), place["desc"]],
			func() -> String: return "보내기\n약품 %s" % GameState.fmt(GameState.expedition_cost(place)),
			func() -> bool: return GameState.expedition_idle_ok(place),
			_send_expedition.bind(id)
		)


func _send_expedition(id: String) -> void:
	var p := GameState.start_expedition(id)
	if not p.is_empty():
		_show_toast(str(p["name"]) + " 출발")


func _expedition_info() -> String:
	var e := GameState.expedition
	if not e.is_empty():
		var p := GameState.person(int(e["pid"]))
		var who: String = p["name"] if not p.is_empty() else ""
		return "원정 중: %s · %d초 남음 (%s)" % [GameState.place_cfg(e["place"])["name"], ceili(float(e["left"])), who]
	return "대기 중인 생존자 1명을 보냅니다. 행운아, 의무병이 먼저 갑니다.\n위험할수록 보상이 크고, 다치면 2분 동안 일하지 못해요."


func _build_floors() -> void:
	_info(func() -> String: return "층마다 웨이브 %d개를 막으면 위층으로 올라갑니다.\n클리어한 층의 패시브는 위층에서도 계속 적용돼요." % int(GameState.c("waves_per_floor")))
	var list: Array = GameState.floors().duplicate()
	list.reverse()
	for f in list:
		var n: int = int(f["n"])
		var floor_name: String = f["name"]
		var passive: String = f["passive"]
		_info(func() -> String: return "%s · %s\n패시브: %s" % [floor_name, _floor_state(n), passive])
	_row(
		_escape_title,
		func() -> String: return "탈출",
		func() -> bool: return GameState.roof,
		_confirm_escape
	)


func _floor_state(n: int) -> String:
	if GameState.cleared(n):
		return "클리어"
	if n == GameState.floor_no:
		return "방어 중 %d/%d" % [GameState.wave, int(GameState.c("waves_per_floor"))]
	return "점령됨"


func _escape_title() -> String:
	if GameState.roof:
		return "옥상 도달! 탈출하면 희망 +%d" % GameState.hope_on_escape()
	return "옥상에 도달하면 헬기로 탈출할 수 있어요\n지금까지 희망 +%d 분량" % GameState.hope_on_escape()


func _hope_title(item: Dictionary) -> String:
	var max_text := ""
	if int(item["max"]) > 0:
		max_text = "/%d" % int(item["max"])
	return "%s Lv.%d%s\n%s" % [item["name"], GameState.hope_level(item["id"]), max_text, item["desc"]]


func _hope_button(item: Dictionary) -> String:
	var k := GameState.hope_count(item, _bulk)
	if k <= 0:
		return "최대"
	return "구매%s\n희망 %s" % [" ×%d" % k if k > 1 else "", GameState.fmt(GameState.hope_cost(item, _bulk))]


func _build_hope() -> void:
	_info(func() -> String: return "희망 포인트 %d점 · 탈출 %d회\n탈출할 때 웨이브 10개당 1점을 받아요." % [GameState.hope_points, GameState.runs])
	for h in GameState.hope_shop():
		var item: Dictionary = h
		var id: String = item["id"]
		_row(
			_hope_title.bind(item),
			_hope_button.bind(item),
			func() -> bool: return GameState.hope_count(item, _bulk) > 0 and GameState.hope_points >= GameState.hope_cost(item, _bulk),
			func() -> void: GameState.buy_hope(id, _bulk)
		)


# ---------------------------------------------------------------- UI 조각

func _row(title_fn: Callable, button_fn: Callable, enabled_fn: Callable, on_press: Callable) -> void:
	var h := HBoxContainer.new()
	var lbl := Label.new()
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(150, 60)
	btn.pressed.connect(on_press)
	h.add_child(lbl)
	h.add_child(btn)
	_panel.add_child(h)
	var update := func() -> void:
		lbl.text = title_fn.call()
		btn.text = button_fn.call()
		btn.disabled = not enabled_fn.call()
	update.call()
	_updaters.append(update)


func _person_row(p: Dictionary) -> void:
	var h := HBoxContainer.new()
	var lbl := Label.new()
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var pick := OptionButton.new()
	pick.custom_minimum_size = Vector2(150, 56)
	var spots: Array = [["idle", "대기"], ["roof", "사수"], ["repair", "수리"]]
	for s in GameState.shops():
		if GameState.shop_levels[s["id"]] > 0:
			spots.append([s["id"], s["name"]])
	for i in spots.size():
		pick.add_item(spots[i][1], i)
		pick.set_item_metadata(i, spots[i][0])
		if spots[i][0] == "roof" and p["trait"] == "coward":
			pick.set_item_disabled(i, true)
	pick.item_selected.connect(_on_pick.bind(pick, int(p["id"])))
	h.add_child(lbl)
	h.add_child(pick)
	_panel.add_child(h)
	var update := func() -> void:
		lbl.text = GameState.person_label(p) + "\n" + GameState.person_detail(p)
		pick.disabled = p["at"] == "exp"
		if p["at"] != "exp" and not pick.get_popup().visible:
			for i in pick.item_count:
				if pick.get_item_metadata(i) == p["at"]:
					pick.select(i)
	update.call()
	_updaters.append(update)


func _on_pick(index: int, pick: OptionButton, pid: int) -> void:
	if GameState.assign(pid, pick.get_item_metadata(index)):
		_rebuild.call_deferred()


## 강화 배수 고르기 (1배, 10배, 100배). 매장, 방어, 희망 탭 위에 붙는다.
func _bulk_bar() -> void:
	var h := HBoxContainer.new()
	var lbl := Label.new()
	lbl.text = "강화 배수"
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(lbl)
	for n in [1, 10, 100]:
		var b := Button.new()
		b.text = "×%d" % n
		b.toggle_mode = true
		b.button_pressed = n == _bulk
		b.custom_minimum_size = Vector2(72, 48)
		b.pressed.connect(_set_bulk.bind(n))
		h.add_child(b)
	_panel.add_child(h)


func _set_bulk(n: int) -> void:
	_bulk = n
	_rebuild()


func _up_label(cost: float, unit: String, n: int) -> String:
	return "강화%s\n%s %s" % [" ×%d" % n if n > 1 else "", unit, GameState.fmt(cost)]


func _skill_button(parent: Control, on_press: Callable) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(0, 48)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(on_press)
	b.visible = false
	parent.add_child(b)
	return b


func _update_skill(b: Button, label: String, unlocked: bool, cooldown: float) -> void:
	b.visible = unlocked
	b.text = "%s %d" % [label, ceili(cooldown)] if cooldown > 0.0 else label
	b.disabled = cooldown > 0.0 or not GameState.wave_active


func _on_fire() -> void:
	if GameState.use_fire():
		_mall.set("fire_left", 0.6)
		_show_toast("화염병 투척!")


func _on_shutter() -> void:
	if GameState.use_shutter():
		_show_toast("셔터를 내렸다! 10초 무적")


func _heading(text: String) -> void:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_color_override("font_color", Color(0.95, 0.72, 0.29))
	_panel.add_child(lbl)


func _info(text_fn: Callable) -> void:
	var lbl := Label.new()
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.add_theme_color_override("font_color", Color(0.75, 0.75, 0.78))
	_panel.add_child(lbl)
	var update := func() -> void:
		lbl.text = text_fn.call()
	update.call()
	_updaters.append(update)


func _show_toast(text: String) -> void:
	_toast.text = text
	_toast.visible = true
	_toast_left = 2.5


func _on_wave_won(reward: float, boss: bool) -> void:
	if boss:
		_show_toast("보스 격파! 식량과 고철 +%s" % GameState.fmt(reward))
	else:
		_show_toast("방어 성공 +%s" % GameState.fmt(reward))


func _on_wave_lost() -> void:
	_show_toast("바리케이드가 뚫렸다! 한 웨이브 후퇴")


func _on_expedition_returned(place_name: String, results: Array) -> void:
	_show_toast("%s 원정대 귀환: %s" % [place_name, ", ".join(results)])


## 랜덤 이벤트 창. 확인은 선택지 a, 취소나 닫기는 선택지 b. 창이 떠 있는 동안 게임은 멈춘다.
func _on_event(id: String) -> void:
	var e := GameState.event_cfg(id)
	var dlg := ConfirmationDialog.new()
	dlg.title = e["title"]
	dlg.dialog_text = GameState.event_text(id)
	dlg.ok_button_text = e["a"]
	dlg.cancel_button_text = e["b"]
	dlg.confirmed.connect(_answer_event.bind(dlg, id, "a"))
	dlg.canceled.connect(_answer_event.bind(dlg, id, "b"))
	add_child(dlg)
	dlg.popup_centered()


func _answer_event(dlg: ConfirmationDialog, id: String, choice: String) -> void:
	if dlg.has_meta("answered"):
		return
	dlg.set_meta("answered", true)
	_show_toast(GameState.answer_event(id, choice))
	dlg.queue_free()


func _on_floor_reached(n: int) -> void:
	var prev: Dictionary = GameState.floors()[n - 2]
	var next: Dictionary = GameState.floors()[n - 1]
	_alert("%d층 진입!" % n, "%s을 지켜냈습니다.\n패시브: %s\n이제 %s의 매장을 열 수 있어요." % [prev["name"], prev["passive"], next["name"]])


func _on_roof_reached() -> void:
	_alert("옥상 도달!", "5층까지 모두 지켜냈습니다.\n헬기를 불러 탈출할 수 있어요. 층 탭에서 탈출하세요.")


func _alert(title: String, text: String) -> void:
	var dlg := AcceptDialog.new()
	dlg.title = title
	dlg.dialog_text = text
	dlg.ok_button_text = "계속"
	dlg.confirmed.connect(dlg.queue_free)
	dlg.close_requested.connect(dlg.queue_free)
	add_child(dlg)
	dlg.popup_centered()


func _confirm_escape() -> void:
	var dlg := ConfirmationDialog.new()
	dlg.title = "탈출"
	dlg.dialog_text = "처음부터 다시 시작하고 층 패시브는 사라집니다.\n희망 +%d을 받고 탈출할까요?" % GameState.hope_on_escape()
	dlg.ok_button_text = "탈출"
	dlg.cancel_button_text = "취소"
	dlg.confirmed.connect(_do_escape)
	dlg.close_requested.connect(dlg.queue_free)
	dlg.canceled.connect(dlg.queue_free)
	dlg.confirmed.connect(dlg.queue_free)
	add_child(dlg)
	dlg.popup_centered()


func _do_escape() -> void:
	var gained := GameState.escape()
	_tab = "hope"
	_rebuild()
	_show_toast("탈출 성공! 희망 +%d" % gained)


func _show_offline(info: Dictionary) -> void:
	var gains: Dictionary = info["gains"]
	var minutes := int(float(info["seconds"]) / 60.0)
	var dlg := AcceptDialog.new()
	dlg.title = "자리를 비운 동안"
	var lost_text := "\n1번 뚫려서 한 웨이브 후퇴" if int(info["lost"]) > 0 else ""
	dlg.dialog_text = "%d분 동안 생존자들이 버텼습니다.\n웨이브 %d개 방어%s\n식량 +%s\n고철 +%s\n약품 +%s" % [
		minutes, int(info["won"]), lost_text, GameState.fmt(gains["food"]), GameState.fmt(gains["scrap"]), GameState.fmt(gains["meds"])]
	dlg.ok_button_text = "받기"
	dlg.confirmed.connect(dlg.queue_free)
	add_child(dlg)
	dlg.popup_centered()
