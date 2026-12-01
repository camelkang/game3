extends Control
## 메인 화면: 위에는 자원과 웨이브, 가운데는 몰 단면도, 아래는 탭 메뉴.
## UI는 코드로 만든다. 디자인이 정해지면 씬(.tscn)으로 옮긴다.

const MallView := preload("res://scripts/mall_view.gd")

const TABS := [
	["shops", "매장"],
	["survivors", "생존자"],
	["defense", "방어"],
	["expedition", "원정"],
	["escape", "탈출"],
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
	GameState.wave_ended.connect(_on_wave_ended)
	GameState.toast.connect(_show_toast)
	_rebuild()

	if not GameState.pending_offline.is_empty():
		_show_offline.call_deferred(GameState.pending_offline)
		GameState.pending_offline = {}


func _process(delta: float) -> void:
	var r := GameState.res
	_res_label.text = "식량 %s (+%s/초)   고철 %s (+%s/초)   약품 %s (+%s/초)" % [
		GameState.fmt(r["food"]), GameState.fmt(GameState.rate_of("food")),
		GameState.fmt(r["scrap"]), GameState.fmt(GameState.rate_of("scrap")),
		GameState.fmt(r["meds"]), GameState.fmt(GameState.rate_of("meds")),
	]
	if GameState.wave_active:
		_wave_label.text = "웨이브 %d 진행 중 · 남은 좀비 %d" % [GameState.wave, GameState.zombies.size()]
	else:
		_wave_label.text = "다음 웨이브 %d까지 %d초 · 희망 %d" % [GameState.wave, ceili(GameState.wave_timer), GameState.hope]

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
		"escape":
			_build_escape()


# ---------------------------------------------------------------- 탭별 화면

func _build_shops() -> void:
	for s in GameState.shops():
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
					GameState.fmt(GameState.shop_rate(id)), GameState.shop_workers[id]],
				func() -> String: return "강화\n고철 %s" % GameState.fmt(GameState.upgrade_cost(id)),
				func() -> bool: return GameState.res["scrap"] >= GameState.upgrade_cost(id),
				func() -> void: GameState.upgrade_shop(id)
			)


func _build_survivors() -> void:
	_info(func() -> String: return "생존자 %d명 · 대기 %d명\n일꾼 1명당 그 매장 생산 +%d%%" % [
		GameState.survivors, GameState.idle_survivors(), int(GameState.c("survivor_bonus") * 100)])
	_row(
		func() -> String: return "생존자 모집",
		func() -> String: return "모집\n식량 %s" % GameState.fmt(GameState.recruit_cost()),
		func() -> bool: return GameState.res["food"] >= GameState.recruit_cost(),
		func() -> void: GameState.recruit()
	)
	_assign_row("roof", func() -> String: return "옥상 사수 %d명" % GameState.shooters)
	for s in GameState.shops():
		var id: String = s["id"]
		var shop_name: String = s["name"]
		if GameState.shop_levels[id] > 0:
			_assign_row(id, func() -> String: return "%s 일꾼 %d명" % [shop_name, GameState.shop_workers[id]])


func _build_defense() -> void:
	_row(
		func() -> String: return "바리케이드 Lv.%d\n내구도 %s / %s" % [
			GameState.barricade_level, GameState.fmt(GameState.barricade_hp), GameState.fmt(GameState.barricade_max_hp())],
		func() -> String: return "강화\n고철 %s" % GameState.fmt(GameState.barricade_cost()),
		func() -> bool: return GameState.res["scrap"] >= GameState.barricade_cost(),
		func() -> void: GameState.upgrade_barricade()
	)
	_info(func() -> String: return "옥상 사수 화력 초당 %s · 탭 한 번에 %s\n사수는 생존자 탭에서 배치합니다" % [
		GameState.fmt(GameState.shooter_dps()), GameState.fmt(GameState.c("tap_damage"))])
	_info(func() -> String: return "웨이브를 막으면 식량과 고철 +%s\n뚫리면 모든 자원 %d%% 손실" % [
		GameState.fmt(GameState.wave_reward()), int(GameState.c("wave_loss_ratio") * 100)])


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


func _build_escape() -> void:
	_info(func() -> String: return "헬기로 탈출하면 진행이 처음부터 다시 시작되지만\n희망 1점마다 모든 생산이 영구히 +%d%%" % int(GameState.c("hope_bonus_per_point") * 100))
	_row(
		func() -> String: return "지금 탈출하면 희망 +%d\n최고 웨이브 %d · 필요 %d" % [
			GameState.hope_on_escape(), GameState.best_wave, int(GameState.c("escape_min_wave"))],
		func() -> String: return "탈출",
		func() -> bool: return GameState.can_escape(),
		_confirm_escape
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


func _on_wave_ended(won: bool, amount: float) -> void:
	if won:
		_show_toast("방어 성공! 식량과 고철 +%s" % GameState.fmt(amount))
	else:
		_show_toast("바리케이드가 뚫렸다! 자원 %d%% 손실" % int(amount * 100))


func _confirm_escape() -> void:
	var dlg := ConfirmationDialog.new()
	dlg.title = "탈출"
	dlg.dialog_text = "진행이 처음부터 다시 시작됩니다.\n희망 +%d을 받고 탈출할까요?" % GameState.hope_on_escape()
	dlg.ok_button_text = "탈출"
	dlg.cancel_button_text = "취소"
	dlg.confirmed.connect(func() -> void: GameState.escape())
	dlg.close_requested.connect(dlg.queue_free)
	dlg.canceled.connect(dlg.queue_free)
	dlg.confirmed.connect(dlg.queue_free)
	add_child(dlg)
	dlg.popup_centered()


func _show_offline(info: Dictionary) -> void:
	var gains: Dictionary = info["gains"]
	var minutes := int(float(info["seconds"]) / 60.0)
	var dlg := AcceptDialog.new()
	dlg.title = "자리를 비운 동안"
	dlg.dialog_text = "%d분 동안 생존자들이 일했습니다.\n식량 +%s\n고철 +%s\n약품 +%s" % [
		minutes, GameState.fmt(gains["food"]), GameState.fmt(gains["scrap"]), GameState.fmt(gains["meds"])]
	dlg.ok_button_text = "받기"
	dlg.confirmed.connect(dlg.queue_free)
	add_child(dlg)
	dlg.popup_centered()
