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

	var mall := MallView.new()
	mall.custom_minimum_size = Vector2(540, 480)
	root.add_child(mall)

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
		_wave_label.text = "%d층 · 웨이브 %d/%d · %s%s" % [gs.floor_no, gs.wave, int(gs.c("waves_per_floor")), state, " · 2배속" if gs.fast() else ""]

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
				GameState.fmt_rate(GameState.shop_rate(id)), GameState.shop_workers[id]],
			func() -> String: return "강화\n고철 %s" % GameState.fmt(GameState.upgrade_cost(id)),
			func() -> bool: return GameState.res["scrap"] >= GameState.upgrade_cost(id),
			func() -> void: GameState.upgrade_shop(id)
		)


func _build_survivors() -> void:
	_info(func() -> String: return "생존자 %d명 · 대기 %d명\n일꾼 1명당 그 매장 생산 +%d%%" % [
		GameState.survivors, GameState.idle_survivors(), int(round(GameState.worker_bonus() * 100))])
	_row(
		func() -> String: return "생존자 모집",
		func() -> String: return "모집\n식량 %s" % GameState.fmt(GameState.recruit_cost()),
		func() -> bool: return GameState.res["food"] >= GameState.recruit_cost(),
		func() -> void: GameState.recruit()
	)
	_assign_row("roof", func() -> String: return "사수 %d명" % GameState.shooters)
	for s in GameState.shops():
		var id: String = s["id"]
		var shop_name: String = s["name"]
		if GameState.shop_levels[id] > 0:
			_assign_row(id, func() -> String: return "%s 일꾼 %d명" % [shop_name, GameState.shop_workers[id]])


func _build_defense() -> void:
	_row(
		func() -> String: return "바리케이드 Lv.%d\n내구도 %s / %s" % [
			GameState.barricade_level, GameState.fmt(max(0.0, GameState.barricade_hp)), GameState.fmt(GameState.barricade_max_hp())],
		func() -> String: return "강화\n고철 %s" % GameState.fmt(GameState.barricade_cost()),
		func() -> bool: return GameState.res["scrap"] >= GameState.barricade_cost(),
		func() -> void: GameState.upgrade_barricade()
	)
	_row(
		func() -> String: return "사수 무기 Lv.%d\n사수 1명당 초당 %s" % [
			GameState.gun_level, GameState.fmt_rate(GameState.per_shooter_dps())],
		func() -> String: return "강화\n약품 %s" % GameState.fmt(GameState.gun_cost()),
		func() -> bool: return GameState.res["meds"] >= GameState.gun_cost(),
		func() -> void: GameState.upgrade_gun()
	)
	_info(func() -> String: return "총 화력 초당 %s · 탭 한 번에 %s\n10웨이브마다 중간 보스, 100번째 웨이브는 층 보스\n뚫리면 자원 %d%%를 잃고 한 웨이브 후퇴" % [
		GameState.fmt_rate(GameState.shooter_dps()), GameState.fmt_rate(GameState.tap_damage()),
		int(GameState.c("wave_loss_ratio") * 100)])


func _build_expedition() -> void:
	_row(
		_expedition_title,
		func() -> String: return "보내기\n약품 %s" % GameState.fmt(GameState.expedition_cost()),
		func() -> bool: return GameState.expedition_left <= 0.0 and GameState.res["meds"] >= GameState.expedition_cost(),
		func() -> void: GameState.start_expedition()
	)


func _expedition_title() -> String:
	if GameState.expedition_left > 0.0:
		return "원정 중 · %d초 남음" % ceili(GameState.expedition_left)
	return "원정 (%d초)\n돌아오면 생존자 1명, 고철 %s" % [
		int(GameState.c("expedition_sec")), GameState.fmt(GameState.expedition_scrap())]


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


func _build_hope() -> void:
	_info(func() -> String: return "희망 포인트 %d점 · 탈출 %d회\n탈출할 때 웨이브 10개당 1점을 받아요." % [GameState.hope_points, GameState.runs])
	for h in GameState.hope_shop():
		var item: Dictionary = h
		var id: String = item["id"]
		_row(
			_hope_title.bind(item),
			func() -> String: return "최대" if GameState.hope_maxed(item) else "구매\n희망 %d" % GameState.hope_cost(item),
			func() -> bool: return not GameState.hope_maxed(item) and GameState.hope_points >= GameState.hope_cost(item),
			func() -> void: GameState.buy_hope(id)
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


func _assign_row(id: String, title_fn: Callable) -> void:
	var h := HBoxContainer.new()
	var lbl := Label.new()
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var minus := Button.new()
	minus.text = "−"
	minus.custom_minimum_size = Vector2(60, 52)
	minus.pressed.connect(func() -> void: GameState.assign(id, -1))
	var plus := Button.new()
	plus.text = "+"
	plus.custom_minimum_size = Vector2(60, 52)
	plus.pressed.connect(func() -> void: GameState.assign(id, 1))
	h.add_child(lbl)
	h.add_child(minus)
	h.add_child(plus)
	_panel.add_child(h)
	var update := func() -> void:
		lbl.text = title_fn.call()
		plus.disabled = GameState.idle_survivors() <= 0
	update.call()
	_updaters.append(update)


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
