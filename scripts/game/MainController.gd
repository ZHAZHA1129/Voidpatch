extends Control
## 《留白拼貼師 Voidpatch》主流程控制器
## 管理完整遊戲狀態機：標題畫面 → 遊玩畫面 → 逐項跳分結算 → 藝廊商店 → 暫停 → 勝利／失敗結算。

const MAX_BADGES := 6
const REROLL_COST := 2

enum ScreenState { TITLE, PLAYING, SCORING, SHOP, END_RUN }

var state: ScreenState = ScreenState.TITLE
var paused: bool = false
var is_portrait: bool = false
var touch_ui_visible: bool = false

# 遊戲模式設定（畫框尺寸與倒數限時）
var selected_grid_size: int = 20
var selected_timer_sec: float = 0.0 # 0 = 基礎模式（無計時）；5 / 10 / 15 = 限時秒數
var piece_time_left: float = 0.0
var _last_warn_sec: int = -1
var size_option_btns: Dictionary = {}  # int -> Button
var timer_option_btns: Dictionary = {} # int -> Button

# 單局進度狀態
var current_day_idx: int = 0
var day_score: int = 0
var total_run_score: int = 0
var best_canvas_score: int = 0
var total_voids_created: int = 0
var attempts_left: int = 2
var gold: int = 0
var owned_badges: Array[String] = []
var bonus_pieces: Array = []

# 單幅畫作狀態
var board: BoardModel = null
var current_piece: Dictionary = {}
var next_piece: Dictionary = {}
var snips_left: int = 1
var scissors_active: bool = false
var current_eval: Dictionary = {}
var last_canvas_eval: Dictionary = {}
var last_canvas_passed_day: bool = false
var last_canvas_early_bonus: int = 0

# 商店貨架狀態
var shop_badges: Array = []
var shop_pieces: Array = []

# 跳分演出計時
var tally_steps: Array = []
var tally_idx: int = 0
var tally_timer: float = 0.0
var tally_running: bool = false

# UI 節點參考
var title_layer: Control
var game_layer: Control
var shop_layer: Control
var scoring_overlay: Control
var pause_overlay: Control
var help_overlay: Control
var end_overlay: Control

var lbl_title_record: Label
var title_panel: PanelContainer
var shop_panel: PanelContainer
var scoring_panel: PanelContainer
var pause_panel: PanelContainer
var help_panel: PanelContainer
var end_panel: PanelContainer

var root_box: BoxContainer
var left_slot: Control
var left_v: BoxContainer
var left_info_box: VBoxContainer
var score_slot: Control
var badge_section_v: VBoxContainer
var right_slot: Control
var cards_box: BoxContainer
var cur_head: Label
var nxt_head: Label
var right_spacer: Control
var board_view: BoardView
var current_card: PieceCardView
var next_card: PieceCardView
var lbl_day_title: Label
var lbl_day_sub: Label
var bar_day_progress: ProgressBar
var lbl_day_progress: Label
var lbl_attempts: Label
var lbl_gold: Label
var lbl_score_formula: Label
var lbl_score_preview: Label
var lbl_void_summary: Label
var lbl_cracks: Label
var lbl_hint_banner: Label
var timer_bar_slot: Control
var bar_timer: ProgressBar
var lbl_timer: Label
var badge_grid: GridContainer
var btn_scissors: Button
var btn_confirm_place: Button
var btn_seal: Button
var btn_mute: Button

# 結算覆蓋層節點
var lbl_scoring_title: Label
var vbox_scoring_steps: VBoxContainer
var lbl_scoring_total: Label
var lbl_scoring_status: Label
var btn_scoring_next: Button

# 商店節點
var lbl_shop_header: Label
var hbox_shop_badges: FlowContainer
var hbox_shop_pieces: FlowContainer
var lbl_shop_owned: Label
var btn_reroll: Button

# 結局節點
var lbl_end_title: Label
var lbl_end_stats: Label

func _ready() -> void:
	randomize()
	touch_ui_visible = DisplayServer.is_touchscreen_available() or OS.has_feature("mobile") or OS.has_feature("android") or OS.has_feature("ios")
	_build_all_ui()
	get_viewport().size_changed.connect(_on_viewport_resized)
	_apply_responsive_layout()
	_show_title()

func _process(delta: float) -> void:
	if tally_running:
		tally_timer -= delta
		if tally_timer <= 0.0:
			_reveal_next_tally_step()
	if state == ScreenState.PLAYING and not paused and not help_overlay.visible and selected_timer_sec > 0.0 and board != null and not current_piece.is_empty():
		piece_time_left = maxf(0.0, piece_time_left - delta)
		_update_timer_ui()
		var ceil_s := int(ceil(piece_time_left))
		if ceil_s <= 3 and ceil_s >= 1 and ceil_s != _last_warn_sec:
			_last_warn_sec = ceil_s
			AudioManager.play_sfx("rotate", 1.35 + float(3 - ceil_s) * 0.12, -8.0)
		if piece_time_left <= 0.0:
			_on_piece_timer_timeout()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_F11:
			_toggle_fullscreen()
			return
		if event.keycode == KEY_ESCAPE:
			if help_overlay.visible:
				help_overlay.visible = false
				return
			if state == ScreenState.PLAYING or state == ScreenState.SHOP:
				_toggle_pause()
				return
		if state == ScreenState.PLAYING and not paused and not help_overlay.visible:
			if event.keycode == KEY_R:
				_rotate_selected()
			elif event.keycode == KEY_F:
				_flip_selected()
			elif event.keycode == KEY_C:
				_toggle_scissors()
			elif event.keycode == KEY_SPACE:
				if board != null and board.pieces_placed >= 2:
					_on_seal_pressed()

# ==============================================================================
# UI 建置
# ==============================================================================

func _build_all_ui() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)

	# 背景畫室深色桌面
	var bg := ColorRect.new()
	bg.color = Color(0.105, 0.095, 0.088, 1.0)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	_build_title_ui()
	_build_game_ui()
	_build_shop_ui()
	_build_scoring_overlay()
	_build_pause_overlay()
	_build_help_overlay()
	_build_end_overlay()

func _build_title_ui() -> void:
	title_layer = CenterContainer.new()
	title_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(title_layer)

	title_panel = PanelContainer.new()
	title_panel.custom_minimum_size = Vector2(660, 560)
	title_layer.add_child(title_panel)

	var title_scroll := ScrollContainer.new()
	title_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	title_panel.add_child(title_scroll)

	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 12)
	title_scroll.add_child(vbox)

	var icon_rect := TextureRect.new()
	icon_rect.texture = GameData.get_tex("res://icon.png")
	icon_rect.custom_minimum_size = Vector2(78, 78)
	icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon_rect.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	vbox.add_child(icon_rect)

	var title := Label.new()
	title.text = "留白拼貼師  VOIDPATCH"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 32)
	title.add_theme_color_override("font_color", Color(0.98, 0.87, 0.56))
	vbox.add_child(title)

	var sub := Label.new()
	sub.text = "拼圖不是為了填滿——用不規則像素碎塊圍出「封閉留白空洞」！\n選擇畫框尺寸與計時規則，開始你的展覽挑戰。"
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override("font_size", 14)
	sub.add_theme_color_override("font_color", Color(0.84, 0.80, 0.72))
	vbox.add_child(sub)

	lbl_title_record = Label.new()
	lbl_title_record.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl_title_record.add_theme_font_size_override("font_size", 13)
	lbl_title_record.add_theme_color_override("font_color", Color(0.55, 0.92, 0.86))
	vbox.add_child(lbl_title_record)

	# --- 模式選擇區：畫框尺寸 (10x10 / 20x20 / 30x30) + 放置限時 (基礎 / 5s / 10s / 15s) ---
	var opt_panel := PanelContainer.new()
	vbox.add_child(opt_panel)
	var opt_v := VBoxContainer.new()
	opt_v.add_theme_constant_override("separation", 8)
	opt_panel.add_child(opt_v)

	var sz_lbl := Label.new()
	sz_lbl.text = "畫框尺寸選擇："
	sz_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sz_lbl.add_theme_font_size_override("font_size", 14)
	sz_lbl.add_theme_color_override("font_color", Color(0.96, 0.88, 0.65))
	opt_v.add_child(sz_lbl)

	var sz_row := HFlowContainer.new()
	sz_row.alignment = FlowContainer.ALIGNMENT_CENTER
	sz_row.add_theme_constant_override("h_separation", 8)
	sz_row.add_theme_constant_override("v_separation", 6)
	opt_v.add_child(sz_row)
	size_option_btns.clear()
	for sz in [10, 20, 30]:
		var b := Button.new()
		b.text = "%d×%d" % [sz, sz]
		b.custom_minimum_size = Vector2(108, 38)
		var sz_cap: int = sz
		b.pressed.connect(func(): _set_grid_size_option(sz_cap))
		sz_row.add_child(b)
		size_option_btns[sz] = b

	var tm_lbl := Label.new()
	tm_lbl.text = "單片放置限時："
	tm_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tm_lbl.add_theme_font_size_override("font_size", 14)
	tm_lbl.add_theme_color_override("font_color", Color(0.96, 0.88, 0.65))
	opt_v.add_child(tm_lbl)

	var tm_row := HFlowContainer.new()
	tm_row.alignment = FlowContainer.ALIGNMENT_CENTER
	tm_row.add_theme_constant_override("h_separation", 8)
	tm_row.add_theme_constant_override("v_separation", 6)
	opt_v.add_child(tm_row)
	timer_option_btns.clear()
	var timer_defs := [
		[0, "基礎模式(無計時)"],
		[5, "5 秒限時"],
		[10, "10 秒限時"],
		[15, "15 秒限時"],
	]
	for td in timer_defs:
		var sec_val: int = int(td[0])
		var b := Button.new()
		b.text = String(td[1])
		b.custom_minimum_size = Vector2(120, 38)
		b.pressed.connect(func(): _set_timer_option(sec_val))
		tm_row.add_child(b)
		timer_option_btns[sec_val] = b

	_refresh_mode_selector_ui()

	var btn_box := VBoxContainer.new()
	btn_box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	btn_box.custom_minimum_size = Vector2(260, 0)
	btn_box.add_theme_constant_override("separation", 10)
	vbox.add_child(btn_box)

	var btn_start := Button.new()
	btn_start.text = "開始新展覽"
	btn_start.add_theme_font_size_override("font_size", 20)
	btn_start.pressed.connect(_start_new_run)
	btn_box.add_child(btn_start)

	var btn_help := Button.new()
	btn_help.text = "玩法圖解與計分規則"
	btn_help.pressed.connect(func(): help_overlay.visible = true)
	btn_box.add_child(btn_help)

	var btn_fs := Button.new()
	btn_fs.text = "切換全螢幕 / 視窗 [F11]"
	btn_fs.pressed.connect(_toggle_fullscreen)
	btn_box.add_child(btn_fs)

	if not OS.has_feature("web"):
		var btn_quit := Button.new()
		btn_quit.text = "離開畫室"
		btn_quit.pressed.connect(func(): get_tree().quit())
		btn_box.add_child(btn_quit)

func _build_game_ui() -> void:
	game_layer = MarginContainer.new()
	game_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	game_layer.add_theme_constant_override("margin_left", 18)
	game_layer.add_theme_constant_override("margin_right", 18)
	game_layer.add_theme_constant_override("margin_top", 14)
	game_layer.add_theme_constant_override("margin_bottom", 14)
	add_child(game_layer)

	root_box = BoxContainer.new()
	root_box.vertical = false
	root_box.add_theme_constant_override("separation", 14)
	game_layer.add_child(root_box)

	# --- 左欄（橫向）／上方精簡資訊欄（手機直向） ---
	left_slot = Control.new()
	left_slot.custom_minimum_size = Vector2(315, 0)
	left_slot.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	left_slot.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_slot.clip_contents = true
	root_box.add_child(left_slot)

	var left_panel := PanelContainer.new()
	left_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	left_panel.clip_contents = true
	left_slot.add_child(left_panel)

	left_v = BoxContainer.new()
	left_v.vertical = true
	left_v.add_theme_constant_override("separation", 8)
	left_panel.add_child(left_v)

	left_info_box = VBoxContainer.new()
	left_info_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_info_box.add_theme_constant_override("separation", 6)
	left_v.add_child(left_info_box)

	lbl_day_title = Label.new()
	lbl_day_title.clip_text = true
	lbl_day_title.add_theme_font_size_override("font_size", 19)
	lbl_day_title.add_theme_color_override("font_color", Color(0.98, 0.85, 0.52))
	left_info_box.add_child(lbl_day_title)

	lbl_day_sub = Label.new()
	lbl_day_sub.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	lbl_day_sub.custom_minimum_size = Vector2(0, 20)
	lbl_day_sub.add_theme_font_size_override("font_size", 13)
	lbl_day_sub.add_theme_color_override("font_color", Color(0.75, 0.71, 0.65))
	left_info_box.add_child(lbl_day_sub)

	bar_day_progress = ProgressBar.new()
	bar_day_progress.custom_minimum_size = Vector2(0, 20)
	bar_day_progress.show_percentage = false
	left_info_box.add_child(bar_day_progress)

	lbl_day_progress = Label.new()
	lbl_day_progress.clip_text = true
	lbl_day_progress.add_theme_font_size_override("font_size", 14)
	left_info_box.add_child(lbl_day_progress)

	var status_row := HBoxContainer.new()
	status_row.add_theme_constant_override("separation", 10)
	left_info_box.add_child(status_row)

	lbl_attempts = Label.new()
	lbl_attempts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_row.add_child(lbl_attempts)

	lbl_gold = Label.new()
	lbl_gold.add_theme_color_override("font_color", Color(0.98, 0.82, 0.36))
	status_row.add_child(lbl_gold)

	lbl_cracks = Label.new()
	lbl_cracks.clip_text = true
	lbl_cracks.add_theme_font_size_override("font_size", 15)
	left_info_box.add_child(lbl_cracks)

	# 即時算分面板（固定高度外殼，預覽文字換行絕不推動其他元件）
	score_slot = Control.new()
	score_slot.custom_minimum_size = Vector2(0, 148)
	score_slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	score_slot.clip_contents = true
	left_v.add_child(score_slot)

	var score_box := PanelContainer.new()
	score_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	score_box.clip_contents = true
	score_slot.add_child(score_box)

	var sv := VBoxContainer.new()
	sv.add_theme_constant_override("separation", 4)
	score_box.add_child(sv)

	var sc_head := Label.new()
	sc_head.text = "本幅畫作即時估值"
	sc_head.add_theme_font_size_override("font_size", 13)
	sc_head.add_theme_color_override("font_color", Color(0.72, 0.68, 0.62))
	sv.add_child(sc_head)

	lbl_score_formula = Label.new()
	lbl_score_formula.clip_text = true
	lbl_score_formula.custom_minimum_size = Vector2(0, 26)
	lbl_score_formula.add_theme_font_size_override("font_size", 18)
	lbl_score_formula.add_theme_color_override("font_color", Color(0.55, 0.96, 0.90))
	sv.add_child(lbl_score_formula)

	lbl_score_preview = Label.new()
	lbl_score_preview.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	lbl_score_preview.custom_minimum_size = Vector2(0, 44)
	lbl_score_preview.clip_text = true
	lbl_score_preview.add_theme_font_size_override("font_size", 13)
	lbl_score_preview.add_theme_color_override("font_color", Color(0.98, 0.88, 0.54))
	sv.add_child(lbl_score_preview)

	lbl_void_summary = Label.new()
	lbl_void_summary.clip_text = true
	lbl_void_summary.custom_minimum_size = Vector2(0, 20)
	lbl_void_summary.add_theme_font_size_override("font_size", 12)
	sv.add_child(lbl_void_summary)

	badge_section_v = VBoxContainer.new()
	badge_section_v.add_theme_constant_override("separation", 6)
	left_v.add_child(badge_section_v)

	badge_section_v.add_child(HSeparator.new())

	var badge_title := Label.new()
	badge_title.text = "已裝備規則徽章（懸停看效果）"
	badge_title.clip_text = true
	badge_title.add_theme_font_size_override("font_size", 13)
	badge_title.add_theme_color_override("font_color", Color(0.78, 0.74, 0.66))
	badge_section_v.add_child(badge_title)

	badge_grid = GridContainer.new()
	badge_grid.columns = 3
	badge_grid.add_theme_constant_override("h_separation", 8)
	badge_grid.add_theme_constant_override("v_separation", 8)
	badge_section_v.add_child(badge_grid)

	# --- 中欄：20x20 畫框舞台 ---
	var center_v := VBoxContainer.new()
	center_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center_v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center_v.alignment = BoxContainer.ALIGNMENT_CENTER
	center_v.add_theme_constant_override("separation", 6)
	root_box.add_child(center_v)

	lbl_hint_banner = Label.new()
	lbl_hint_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl_hint_banner.custom_minimum_size = Vector2(0, 24)
	lbl_hint_banner.clip_text = true
	lbl_hint_banner.add_theme_font_size_override("font_size", 14)
	lbl_hint_banner.add_theme_color_override("font_color", Color(0.92, 0.86, 0.74))
	center_v.add_child(lbl_hint_banner)

	# 倒數計時條（固定高度外殼，絕不牽動下方畫框位移）
	timer_bar_slot = Control.new()
	timer_bar_slot.custom_minimum_size = Vector2(0, 24)
	timer_bar_slot.visible = false
	center_v.add_child(timer_bar_slot)

	var tm_h := HBoxContainer.new()
	tm_h.set_anchors_preset(Control.PRESET_FULL_RECT)
	tm_h.alignment = BoxContainer.ALIGNMENT_CENTER
	tm_h.add_theme_constant_override("separation", 10)
	timer_bar_slot.add_child(tm_h)

	lbl_timer = Label.new()
	lbl_timer.custom_minimum_size = Vector2(126, 22)
	lbl_timer.add_theme_font_size_override("font_size", 14)
	lbl_timer.add_theme_color_override("font_color", Color(1.0, 0.88, 0.45))
	tm_h.add_child(lbl_timer)

	bar_timer = ProgressBar.new()
	bar_timer.custom_minimum_size = Vector2(260, 18)
	bar_timer.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar_timer.show_percentage = false
	tm_h.add_child(bar_timer)

	var board_center := CenterContainer.new()
	center_v.add_child(board_center)

	board_view = BoardView.new()
	board_view.cell_clicked.connect(_on_board_cell_clicked)
	board_view.right_clicked.connect(_rotate_selected)
	board_view.hover_preview_changed.connect(_on_hover_preview_changed)
	board_view.touch_mode_detected.connect(_on_touch_mode_detected)
	board_center.add_child(board_view)

	# --- 右欄（橫向）／下方拇指操作區（手機直向） ---
	right_slot = Control.new()
	right_slot.custom_minimum_size = Vector2(268, 0)
	right_slot.size_flags_horizontal = Control.SIZE_SHRINK_END
	right_slot.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_slot.clip_contents = true
	root_box.add_child(right_slot)

	var right_panel := PanelContainer.new()
	right_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	right_panel.clip_contents = true
	right_slot.add_child(right_panel)

	var right_v := VBoxContainer.new()
	right_v.add_theme_constant_override("separation", 6)
	right_panel.add_child(right_v)

	cards_box = BoxContainer.new()
	cards_box.vertical = true
	cards_box.add_theme_constant_override("separation", 6)
	right_v.add_child(cards_box)

	var cur_col := VBoxContainer.new()
	cur_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cur_col.add_theme_constant_override("separation", 4)
	cards_box.add_child(cur_col)

	cur_head = Label.new()
	cur_head.text = "當前隨機碎塊（1～5 格）"
	cur_head.clip_text = true
	cur_head.add_theme_font_size_override("font_size", 13)
	cur_head.add_theme_color_override("font_color", Color(0.98, 0.86, 0.56))
	cur_col.add_child(cur_head)

	current_card = PieceCardView.new()
	current_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	current_card.cell_snipped.connect(_on_card_cell_snipped)
	cur_col.add_child(current_card)

	var nxt_col := VBoxContainer.new()
	nxt_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nxt_col.add_theme_constant_override("separation", 4)
	cards_box.add_child(nxt_col)

	nxt_head = Label.new()
	nxt_head.text = "下一個方塊（不可切換）"
	nxt_head.clip_text = true
	nxt_head.add_theme_font_size_override("font_size", 13)
	nxt_head.add_theme_color_override("font_color", Color(0.62, 0.88, 0.88))
	nxt_col.add_child(nxt_head)

	next_card = PieceCardView.new()
	next_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nxt_col.add_child(next_card)

	var tools_row := HBoxContainer.new()
	tools_row.add_theme_constant_override("separation", 6)
	right_v.add_child(tools_row)

	var btn_rot := Button.new()
	btn_rot.text = "旋轉 [R]"
	btn_rot.icon = GameData.get_tex("res://assets/icons/tool_rotate.png")
	btn_rot.custom_minimum_size = Vector2(0, 40)
	btn_rot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_rot.pressed.connect(_rotate_selected)
	tools_row.add_child(btn_rot)

	var btn_flip := Button.new()
	btn_flip.text = "翻轉 [F]"
	btn_flip.icon = GameData.get_tex("res://assets/icons/tool_flip.png")
	btn_flip.custom_minimum_size = Vector2(0, 40)
	btn_flip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_flip.pressed.connect(_flip_selected)
	tools_row.add_child(btn_flip)

	var action_row := HBoxContainer.new()
	action_row.add_theme_constant_override("separation", 6)
	right_v.add_child(action_row)

	btn_scissors = Button.new()
	btn_scissors.text = "剪刀 [C]（1）"
	btn_scissors.icon = GameData.get_tex("res://assets/icons/tool_scissors.png")
	btn_scissors.custom_minimum_size = Vector2(0, 42)
	btn_scissors.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_scissors.pressed.connect(_toggle_scissors)
	action_row.add_child(btn_scissors)

	btn_confirm_place = Button.new()
	btn_confirm_place.text = "✓ 確認放置"
	btn_confirm_place.custom_minimum_size = Vector2(0, 42)
	btn_confirm_place.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_confirm_place.add_theme_color_override("font_color", Color(0.55, 1.0, 0.72))
	btn_confirm_place.visible = touch_ui_visible
	btn_confirm_place.disabled = true
	btn_confirm_place.pressed.connect(func(): board_view.confirm_current_placement())
	action_row.add_child(btn_confirm_place)

	btn_seal = Button.new()
	btn_seal.text = "封框結算 [Space]"
	btn_seal.icon = GameData.get_tex("res://assets/icons/tool_seal.png")
	btn_seal.custom_minimum_size = Vector2(0, 46)
	btn_seal.add_theme_font_size_override("font_size", 16)
	btn_seal.pressed.connect(_on_seal_pressed)
	right_v.add_child(btn_seal)

	right_spacer = Control.new()
	right_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_v.add_child(right_spacer)

	var util_row := HBoxContainer.new()
	util_row.add_theme_constant_override("separation", 6)
	right_v.add_child(util_row)

	btn_mute = Button.new()
	btn_mute.text = "音效：開"
	btn_mute.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_mute.pressed.connect(_toggle_mute)
	util_row.add_child(btn_mute)

	var btn_rules := Button.new()
	btn_rules.text = "規則"
	btn_rules.pressed.connect(func(): help_overlay.visible = true)
	util_row.add_child(btn_rules)

	var btn_pause := Button.new()
	btn_pause.text = "暫停"
	btn_pause.pressed.connect(_toggle_pause)
	util_row.add_child(btn_pause)

func _build_shop_ui() -> void:
	shop_layer = CenterContainer.new()
	shop_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(shop_layer)

	shop_panel = PanelContainer.new()
	shop_panel.custom_minimum_size = Vector2(940, 620)
	shop_layer.add_child(shop_panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	shop_panel.add_child(v)

	lbl_shop_header = Label.new()
	lbl_shop_header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl_shop_header.add_theme_font_size_override("font_size", 24)
	lbl_shop_header.add_theme_color_override("font_color", Color(0.98, 0.85, 0.50))
	v.add_child(lbl_shop_header)

	lbl_shop_owned = Label.new()
	lbl_shop_owned.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl_shop_owned.add_theme_font_size_override("font_size", 14)
	lbl_shop_owned.add_theme_color_override("font_color", Color(0.75, 0.88, 0.86))
	v.add_child(lbl_shop_owned)

	var shop_scroll := ScrollContainer.new()
	shop_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	shop_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(shop_scroll)

	var sv_shop := VBoxContainer.new()
	sv_shop.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sv_shop.add_theme_constant_override("separation", 12)
	shop_scroll.add_child(sv_shop)

	var b_sec := Label.new()
	b_sec.text = "【規則徽章】（最多裝備 6 枚，直接改寫算分規則）"
	b_sec.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b_sec.add_theme_font_size_override("font_size", 15)
	sv_shop.add_child(b_sec)

	hbox_shop_badges = HFlowContainer.new()
	hbox_shop_badges.alignment = FlowContainer.ALIGNMENT_CENTER
	hbox_shop_badges.add_theme_constant_override("h_separation", 12)
	hbox_shop_badges.add_theme_constant_override("v_separation", 12)
	sv_shop.add_child(hbox_shop_badges)

	var p_sec := Label.new()
	p_sec.text = "【稀有不規則碎塊】（加入隨機生成池，更容易圍出高倍率空洞）"
	p_sec.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	p_sec.add_theme_font_size_override("font_size", 15)
	sv_shop.add_child(p_sec)

	hbox_shop_pieces = HFlowContainer.new()
	hbox_shop_pieces.alignment = FlowContainer.ALIGNMENT_CENTER
	hbox_shop_pieces.add_theme_constant_override("h_separation", 14)
	hbox_shop_pieces.add_theme_constant_override("v_separation", 12)
	sv_shop.add_child(hbox_shop_pieces)

	var foot := HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_CENTER
	foot.add_theme_constant_override("separation", 20)
	v.add_child(foot)

	btn_reroll = Button.new()
	btn_reroll.text = "重整貨架（%d G）" % REROLL_COST
	btn_reroll.pressed.connect(_on_shop_reroll)
	foot.add_child(btn_reroll)

	var btn_next := Button.new()
	btn_next.text = "前往下一展覽日 →"
	btn_next.add_theme_font_size_override("font_size", 18)
	btn_next.pressed.connect(_advance_to_next_day)
	foot.add_child(btn_next)

func _build_scoring_overlay() -> void:
	scoring_overlay = ColorRect.new()
	scoring_overlay.color = Color(0.04, 0.035, 0.03, 0.78)
	scoring_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(scoring_overlay)

	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	scoring_overlay.add_child(cc)

	scoring_panel = PanelContainer.new()
	scoring_panel.custom_minimum_size = Vector2(540, 480)
	cc.add_child(scoring_panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	scoring_panel.add_child(v)

	lbl_scoring_title = Label.new()
	lbl_scoring_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl_scoring_title.add_theme_font_size_override("font_size", 24)
	v.add_child(lbl_scoring_title)

	v.add_child(HSeparator.new())

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 240)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(scroll)

	vbox_scoring_steps = VBoxContainer.new()
	vbox_scoring_steps.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox_scoring_steps.add_theme_constant_override("separation", 6)
	scroll.add_child(vbox_scoring_steps)

	v.add_child(HSeparator.new())

	lbl_scoring_total = Label.new()
	lbl_scoring_total.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl_scoring_total.add_theme_font_size_override("font_size", 28)
	lbl_scoring_total.add_theme_color_override("font_color", Color(0.98, 0.86, 0.48))
	v.add_child(lbl_scoring_total)

	lbl_scoring_status = Label.new()
	lbl_scoring_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl_scoring_status.add_theme_font_size_override("font_size", 15)
	v.add_child(lbl_scoring_status)

	btn_scoring_next = Button.new()
	btn_scoring_next.text = "繼續"
	btn_scoring_next.add_theme_font_size_override("font_size", 18)
	btn_scoring_next.pressed.connect(_on_scoring_continue)
	v.add_child(btn_scoring_next)

func _build_pause_overlay() -> void:
	pause_overlay = ColorRect.new()
	pause_overlay.color = Color(0.03, 0.03, 0.03, 0.80)
	pause_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(pause_overlay)

	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	pause_overlay.add_child(cc)

	pause_panel = PanelContainer.new()
	pause_panel.custom_minimum_size = Vector2(360, 320)
	cc.add_child(pause_panel)

	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 12)
	pause_panel.add_child(v)

	var t := Label.new()
	t.text = "畫室暫停"
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.add_theme_font_size_override("font_size", 26)
	v.add_child(t)

	var b_resume := Button.new()
	b_resume.text = "繼續創作"
	b_resume.pressed.connect(_toggle_pause)
	v.add_child(b_resume)

	var b_restart := Button.new()
	b_restart.text = "重新開始本局"
	b_restart.pressed.connect(func():
		paused = false
		pause_overlay.visible = false
		_start_new_run()
	)
	v.add_child(b_restart)

	var b_help := Button.new()
	b_help.text = "查看玩法說明"
	b_help.pressed.connect(func(): help_overlay.visible = true)
	v.add_child(b_help)

	var b_fs := Button.new()
	b_fs.text = "切換全螢幕 / 視窗 [F11]"
	b_fs.pressed.connect(_toggle_fullscreen)
	v.add_child(b_fs)

	var b_title := Button.new()
	b_title.text = "返回主選單"
	b_title.pressed.connect(func():
		paused = false
		pause_overlay.visible = false
		_show_title()
	)
	v.add_child(b_title)

func _build_help_overlay() -> void:
	help_overlay = ColorRect.new()
	help_overlay.color = Color(0.03, 0.03, 0.03, 0.86)
	help_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(help_overlay)

	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	help_overlay.add_child(cc)

	help_panel = PanelContainer.new()
	help_panel.custom_minimum_size = Vector2(680, 520)
	cc.add_child(help_panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	help_panel.add_child(v)

	var t := Label.new()
	t.text = "《留白拼貼師》玩法圖解"
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.add_theme_font_size_override("font_size", 24)
	t.add_theme_color_override("font_color", Color(0.98, 0.86, 0.52))
	v.add_child(t)

	var help_scroll := ScrollContainer.new()
	help_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	help_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(help_scroll)

	var body := Label.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_theme_font_size_override("font_size", 15)
	body.text = """1. 核心反直覺規則（可選 10×10 / 20×20 / 30×30）：不要填滿，要刻意「圍出封閉留白空洞」！
   • 孤島小窗（1 格完全包圍空洞）：+0.60× 倍率
   • 細長裂隙（2~4 格寬度 1 的裂縫）：+0.50× 倍率
   • 異形孔洞（2~6 格非矩形不規則洞）：+0.45× 倍率
   • 畫中留白（大型封閉空洞）：+0.35× 倍率（10×10 上限 18 格、20×20 上限 24 格、30×30 上限 36 格）
   • 同時圍出 3 個以上獨立空洞，額外觸發「多洞交響 +0.50×」！

2. 隨機 1～5 格碎塊流與限時模式：
   • 每塊碎塊皆由 1～5 格隨機形狀與花紋生成，無法選牌，右側／下方僅預告「下一個方塊」。
   • 主選單可切換「基礎模式（無計時）」或「5 秒／10 秒／15 秒限時放置」；倒數歸零時會依目前瞄準處（或隨機空位）自動落子！
   • 兩種「不同花紋」的碎塊邊緣相鄰，每段 +12 基礎分（同花紋相鄰不加分）。

3. 停手或硬塞博弈（裂痕上限）：
   • 碎塊可重疊蓋在舊碎塊上，但每重疊 1 格會產生 1 處裂痕（每處 -15 分）。
   • 第 4 片起，每多放 1 片額外 +0.25× 風險倍率！
   • 滿 2 片即可隨時按【封框結算】安全入袋；若裂痕超過上限，畫作會「碎裂」，分數只剩 40%！

4. 電腦與手機／平板操作：
   • 電腦滑鼠：左鍵放置｜右鍵或 [R] 旋轉｜[F] 翻轉｜[C] 像素剪刀｜[Space] 封框｜[F11] 全螢幕
   • 手機／平板觸控：在畫框上按住拖曳瞄準（自動微上移避免手指遮擋），接著「再次點擊預覽區」或按下【✓ 確認放置】即可落子！"""
	help_scroll.add_child(body)

	var b_close := Button.new()
	b_close.text = "我明白了，開始創作！"
	b_close.pressed.connect(func(): help_overlay.visible = false)
	v.add_child(b_close)

func _build_end_overlay() -> void:
	end_overlay = ColorRect.new()
	end_overlay.color = Color(0.04, 0.035, 0.03, 0.88)
	end_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(end_overlay)

	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	end_overlay.add_child(cc)

	end_panel = PanelContainer.new()
	end_panel.custom_minimum_size = Vector2(520, 390)
	cc.add_child(end_panel)

	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 14)
	end_panel.add_child(v)

	lbl_end_title = Label.new()
	lbl_end_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl_end_title.add_theme_font_size_override("font_size", 30)
	v.add_child(lbl_end_title)

	lbl_end_stats = Label.new()
	lbl_end_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl_end_stats.add_theme_font_size_override("font_size", 16)
	v.add_child(lbl_end_stats)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 16)
	v.add_child(row)

	var b_again := Button.new()
	b_again.text = "再來一局"
	b_again.add_theme_font_size_override("font_size", 18)
	b_again.pressed.connect(_start_new_run)
	row.add_child(b_again)

	var b_home := Button.new()
	b_home.text = "返回主選單"
	b_home.pressed.connect(_show_title)
	row.add_child(b_home)

# ==============================================================================
# 畫面切換與單局初始化
# ==============================================================================

func _hide_all_layers() -> void:
	title_layer.visible = false
	game_layer.visible = false
	shop_layer.visible = false
	scoring_overlay.visible = false
	pause_overlay.visible = false
	help_overlay.visible = false
	end_overlay.visible = false

func _show_title() -> void:
	state = ScreenState.TITLE
	paused = false
	tally_running = false
	_hide_all_layers()
	title_layer.visible = true
	if GameData.total_runs > 0:
		lbl_title_record.text = "歷史最高總分：%d 分｜最高抵達第 %d 日｜累計展覽：%d 場" % [GameData.best_score, GameData.best_day, GameData.total_runs]
	else:
		lbl_title_record.text = "7 日獨立展覽挑戰・首次開展"

func _start_new_run() -> void:
	AudioManager.ensure_bgm_playing()
	current_day_idx = 0
	total_run_score = 0
	best_canvas_score = 0
	total_voids_created = 0
	gold = 3
	owned_badges.clear()
	bonus_pieces.clear()
	_start_exhibition_day()

func _get_current_exhibition() -> Dictionary:
	if current_day_idx < GameData.exhibitions.size():
		return GameData.exhibitions[current_day_idx]
	return GameData.exhibitions[GameData.exhibitions.size() - 1]

func _start_exhibition_day() -> void:
	var ex := _get_current_exhibition()
	day_score = 0
	attempts_left = int(ex["attempts"])
	_start_new_canvas()

func _start_new_canvas() -> void:
	state = ScreenState.PLAYING
	paused = false
	tally_running = false
	_hide_all_layers()
	game_layer.visible = true

	var max_cracks := BoardModel.BASE_MAX_CRACKS + (2 if owned_badges.has("anti_crack_resin") else 0)
	board = BoardModel.new(max_cracks, selected_grid_size)
	snips_left = 1 + (2 if owned_badges.has("sharp_scissors") else 0)
	scissors_active = false
	board_view.clear_stamp()
	board_view.clear_preview()
	board_view.input_enabled = true

	# 初始化倒數計時條
	_reset_piece_timer()
	timer_bar_slot.visible = selected_timer_sec > 0.0
	_apply_responsive_layout()

	# 隨機生成「當前碎塊」與「下一個方塊」預告
	current_piece = GameData.generate_random_piece(bonus_pieces)
	next_piece = GameData.generate_random_piece(bonus_pieces)

	_recompute_board_and_ui()

func _set_grid_size_option(sz: int) -> void:
	selected_grid_size = sz
	AudioManager.play_sfx("rotate", 1.1, -6.0)
	_refresh_mode_selector_ui()

func _set_timer_option(sec_val: int) -> void:
	selected_timer_sec = float(sec_val)
	AudioManager.play_sfx("rotate", 1.25, -6.0)
	_refresh_mode_selector_ui()

func _refresh_mode_selector_ui() -> void:
	for sz in size_option_btns.keys():
		var b: Button = size_option_btns[sz]
		var active: bool = (int(sz) == selected_grid_size)
		b.text = ("★ %d×%d" % [sz, sz]) if active else ("%d×%d" % [sz, sz])
		b.add_theme_color_override("font_color", Color(1.0, 0.90, 0.45) if active else Color(0.84, 0.80, 0.74))
	var names := {0: "基礎(無計時)", 5: "5 秒限時", 10: "10 秒限時", 15: "15 秒限時"}
	for sec_val in timer_option_btns.keys():
		var b: Button = timer_option_btns[sec_val]
		var active: bool = (int(sec_val) == int(selected_timer_sec))
		b.text = ("★ " + String(names[sec_val])) if active else String(names[sec_val])
		b.add_theme_color_override("font_color", Color(0.55, 1.0, 0.88) if active else Color(0.84, 0.80, 0.74))

func _get_mode_tag() -> String:
	var t_tag := "基礎模式" if selected_timer_sec <= 0.0 else ("%d秒限時" % int(selected_timer_sec))
	return "%d×%d｜%s" % [selected_grid_size, selected_grid_size, t_tag]

func _reset_piece_timer() -> void:
	piece_time_left = selected_timer_sec
	_last_warn_sec = -1
	_update_timer_ui()

func _update_timer_ui() -> void:
	if timer_bar_slot == null or selected_timer_sec <= 0.0:
		return
	bar_timer.max_value = selected_timer_sec
	bar_timer.value = piece_time_left
	lbl_timer.text = "⏱ 剩餘：%.1f 秒" % piece_time_left
	if piece_time_left <= 2.5:
		lbl_timer.add_theme_color_override("font_color", Color(1.0, 0.35, 0.32))
		bar_timer.modulate = Color(1.0, 0.40, 0.36)
	elif piece_time_left <= selected_timer_sec * 0.45:
		lbl_timer.add_theme_color_override("font_color", Color(1.0, 0.72, 0.32))
		bar_timer.modulate = Color(1.0, 0.78, 0.38)
	else:
		lbl_timer.add_theme_color_override("font_color", Color(0.58, 0.98, 0.90))
		bar_timer.modulate = Color(0.55, 0.96, 0.88)

func _on_piece_timer_timeout() -> void:
	if state != ScreenState.PLAYING or board == null or current_piece.is_empty():
		return
	var target_origin: Vector2i
	if board_view.hover_valid:
		target_origin = board_view.hover_origin
	else:
		target_origin = board.find_random_origin(current_piece["cells"], true)
	_place_piece_at(target_origin, true)

func _clone_piece(p: Dictionary) -> Dictionary:
	var cells_copy: Array[Vector2i] = []
	for c in p["cells"]:
		cells_copy.append(Vector2i(c.x, c.y))
	return {
		"shape_id": p["shape_id"],
		"name": p["name"],
		"texture_id": p["texture_id"],
		"cells": cells_copy,
		"rarity": p.get("rarity", "common"),
	}

# ==============================================================================
# 遊玩操作與放置邏輯
# ==============================================================================

func _rotate_selected() -> void:
	if state != ScreenState.PLAYING or paused or current_piece.is_empty():
		return
	current_piece["cells"] = BoardModel.rotate_cells_cw(current_piece["cells"])
	AudioManager.play_sfx("rotate", 1.0)
	_refresh_hand_ui()

func _flip_selected() -> void:
	if state != ScreenState.PLAYING or paused or current_piece.is_empty():
		return
	current_piece["cells"] = BoardModel.flip_cells_h(current_piece["cells"])
	AudioManager.play_sfx("rotate", 0.85)
	_refresh_hand_ui()

func _toggle_scissors() -> void:
	if state != ScreenState.PLAYING or paused or current_piece.is_empty():
		return
	if snips_left <= 0 or current_piece["cells"].size() < 2:
		AudioManager.play_sfx("crack", 0.7, -6.0)
		return
	scissors_active = not scissors_active
	AudioManager.play_sfx("rotate", 1.35)
	_refresh_hand_ui()
	_refresh_hint_banner()

func _on_card_cell_snipped(cell: Vector2i) -> void:
	if not scissors_active or snips_left <= 0 or current_piece.is_empty():
		return
	if not BoardModel.can_snip_cell(current_piece["cells"], cell):
		return
	current_piece["cells"] = BoardModel.snip_cell(current_piece["cells"], cell)
	snips_left -= 1
	scissors_active = false
	AudioManager.play_sfx("snip", 1.0)
	_refresh_hand_ui()
	_refresh_hint_banner()

func _on_board_cell_clicked(origin: Vector2i) -> void:
	_place_piece_at(origin, false)

func _place_piece_at(origin: Vector2i, auto_timed_out: bool) -> void:
	if state != ScreenState.PLAYING or paused or current_piece.is_empty():
		return
	var piece: Dictionary = current_piece
	var prev_voids: int = int(current_eval.get("valid_void_count", 0))
	var res := board.place_piece(piece["cells"], origin, String(piece["texture_id"]))
	if not bool(res["placed"]):
		return

	scissors_active = false
	var new_cracks: int = int(res["new_cracks"])
	var shattered: bool = bool(res["shattered"])
	var has_kintsugi := owned_badges.has("kintsugi_master")

	# 推進隨機佇列並重置限時倒數
	current_piece = next_piece
	next_piece = GameData.generate_random_piece(bonus_pieces)
	_reset_piece_timer()
	if board_view.is_touch_device:
		board_view.clear_preview()
	_recompute_board_and_ui()

	var center_pos := Vector2(origin) + Vector2(BoardModel.get_bounds_size(piece["cells"])) * 0.5
	var new_voids: int = int(current_eval.get("valid_void_count", 0))

	if auto_timed_out:
		board_view.spawn_popup("⏱ 時間到・自動落子！", center_pos + Vector2(0, -1.2), Color(1.0, 0.72, 0.32))

	if shattered:
		AudioManager.play_sfx("shatter", 1.0, 0.0)
		board_view.spawn_popup("裂痕超載・畫作碎裂！", center_pos, Color(1.0, 0.25, 0.25))
		_begin_scoring(true)
		return

	if new_cracks > 0:
		if has_kintsugi:
			AudioManager.play_sfx("kintsugi", 1.0)
			board_view.spawn_popup("金繼修復 +%d！" % (new_cracks * 35), center_pos, Color(1.0, 0.90, 0.35))
		else:
			AudioManager.play_sfx("crack", 1.0)
			board_view.spawn_popup("裂痕 +%d" % new_cracks, center_pos, Color(1.0, 0.45, 0.35))
	else:
		AudioManager.play_sfx("place", randf_range(0.95, 1.08))

	if new_voids > prev_voids:
		AudioManager.play_sfx("void_chime", 1.0 + 0.08 * float(new_voids - 1))
		board_view.spawn_popup("圍出封閉留白！", center_pos + Vector2(0, -0.7), Color(0.45, 1.0, 0.92))

	# 檢查當前碎塊是否完全無法安全放置
	if not board.has_any_safe_placement([current_piece]) and snips_left <= 0:
		lbl_hint_banner.text = "警告：當前碎塊已無法安全放入！建議立即按【封框結算】保全分數！"
		lbl_hint_banner.add_theme_color_override("font_color", Color(1.0, 0.52, 0.42))

func _on_hover_preview_changed(has_preview: bool, placement_info: Dictionary, preview_eval: Dictionary) -> void:
	if btn_confirm_place != null:
		btn_confirm_place.visible = touch_ui_visible or is_portrait
		btn_confirm_place.disabled = not has_preview
	if not has_preview:
		lbl_score_preview.text = "拖曳畫框瞄準落點預覽分數" if (touch_ui_visible or is_portrait) else "移動滑鼠到畫框上預覽分數變化"
		lbl_score_preview.add_theme_color_override("font_color", Color(0.75, 0.72, 0.65))
		if btn_confirm_place != null:
			btn_confirm_place.text = "先點畫框瞄準"
		return
	var cur_s: int = int(current_eval.get("final_score", 0))
	var nxt_s: int = int(preview_eval.get("final_score", 0))
	var delta := nxt_s - cur_s
	var sign_str := "+" if delta >= 0 else ""
	if bool(placement_info.get("would_shatter", false)):
		lbl_score_preview.text = "⚠ 放置將超載碎裂！估值驟降至 %d" % nxt_s
		lbl_score_preview.add_theme_color_override("font_color", Color(1.0, 0.35, 0.32))
		if btn_confirm_place != null:
			btn_confirm_place.text = "⚠ 強制放置(碎裂)"
	else:
		var c_add: int = int(placement_info.get("new_cracks", 0))
		var crack_note := ""
		if c_add > 0:
			crack_note = "（金繼 +%d）" % c_add if owned_badges.has("kintsugi_master") else "（裂痕 +%d）" % c_add
		lbl_score_preview.text = "放置預估：%d → %d（%s%d）%s" % [cur_s, nxt_s, sign_str, delta, crack_note]
		lbl_score_preview.add_theme_color_override("font_color", Color(0.58, 1.0, 0.72) if delta >= 0 else Color(1.0, 0.65, 0.45))
		if btn_confirm_place != null:
			btn_confirm_place.text = "✓ 確認放置"

func _on_touch_mode_detected() -> void:
	touch_ui_visible = true
	if btn_confirm_place != null:
		btn_confirm_place.visible = true
	_refresh_hint_banner()

func _on_viewport_resized() -> void:
	_apply_responsive_layout()

func _apply_responsive_layout() -> void:
	if root_box == null:
		return
	var win_sz := Vector2(get_window().size)
	if win_sz.x <= 10.0 or win_sz.y <= 10.0:
		win_sz = get_viewport_rect().size
	var portrait := win_sz.y > win_sz.x * 1.05
	var root := get_tree().root
	var target_scale := 1.0
	if portrait:
		# 讓直握手機／直向平板的邏輯寬度維持在約 700px，字體與觸控按鈕清晰好按
		target_scale = 1.82
	if absf(root.content_scale_factor - target_scale) > 0.02:
		root.content_scale_factor = target_scale
		call_deferred("_apply_responsive_layout")
		return

	is_portrait = portrait
	var vp := get_viewport_rect().size
	if vp.x <= 10.0 or vp.y <= 10.0:
		vp = Vector2(1280, 720)

	if is_portrait:
		game_layer.add_theme_constant_override("margin_left", 10)
		game_layer.add_theme_constant_override("margin_right", 10)
		game_layer.add_theme_constant_override("margin_top", 8)
		game_layer.add_theme_constant_override("margin_bottom", 8)
		root_box.vertical = true
		root_box.add_theme_constant_override("separation", 8)

		# 頂部雙欄精簡 HUD
		left_slot.custom_minimum_size = Vector2(0, 162)
		left_slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		left_slot.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		left_v.vertical = false
		score_slot.custom_minimum_size = Vector2(0, 138)
		badge_section_v.visible = false

		# 底部拇指操作區（並排顯示當前碎塊與下一個方塊）
		right_slot.custom_minimum_size = Vector2(0, 290)
		right_slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		right_slot.size_flags_vertical = Control.SIZE_SHRINK_END
		cards_box.vertical = false
		right_spacer.visible = false

		# 計算手機螢幕上能容納的最大畫框格寬（支援 10x10 / 20x20 / 30x30）
		var extra_timer_h := 30.0 if selected_timer_sec > 0.0 else 0.0
		var avail_w := vp.x - 24.0
		var avail_h := vp.y - 162.0 - 290.0 - 62.0 - extra_timer_h
		var best_cell := int(floor((minf(avail_w, avail_h) - float(BoardView.FRAME_PAD * 2)) / float(selected_grid_size)))
		board_view.set_grid_and_cell_size(selected_grid_size, clampi(best_cell, 12, 58))
	else:
		game_layer.add_theme_constant_override("margin_left", 18)
		game_layer.add_theme_constant_override("margin_right", 18)
		game_layer.add_theme_constant_override("margin_top", 14)
		game_layer.add_theme_constant_override("margin_bottom", 14)
		root_box.vertical = false
		root_box.add_theme_constant_override("separation", 14)

		left_slot.custom_minimum_size = Vector2(315, 0)
		left_slot.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		left_slot.size_flags_vertical = Control.SIZE_EXPAND_FILL
		left_v.vertical = true
		score_slot.custom_minimum_size = Vector2(0, 148)
		badge_section_v.visible = true

		right_slot.custom_minimum_size = Vector2(268, 0)
		right_slot.size_flags_horizontal = Control.SIZE_SHRINK_END
		right_slot.size_flags_vertical = Control.SIZE_EXPAND_FILL
		cards_box.vertical = true
		right_spacer.visible = true

		var extra_timer_h := 30.0 if selected_timer_sec > 0.0 else 0.0
		var avail_w := vp.x - 315.0 - 268.0 - 72.0
		var avail_h := vp.y - 68.0 - extra_timer_h
		var best_cell := int(floor((minf(avail_w, avail_h) - float(BoardView.FRAME_PAD * 2)) / float(selected_grid_size)))
		board_view.set_grid_and_cell_size(selected_grid_size, clampi(best_cell, 14, 56))

	if btn_confirm_place != null:
		btn_confirm_place.visible = touch_ui_visible or is_portrait

	# 讓所有彈出面板自動適配手機／平板螢幕寬高，不超出邊界
	_clamp_panel(title_panel, 660.0, 560.0, vp)
	_clamp_panel(shop_panel, 940.0, 620.0, vp)
	_clamp_panel(scoring_panel, 540.0, 480.0, vp)
	_clamp_panel(pause_panel, 360.0, 340.0, vp)
	_clamp_panel(help_panel, 680.0, 520.0, vp)
	_clamp_panel(end_panel, 520.0, 390.0, vp)

func _clamp_panel(p: PanelContainer, max_w: float, max_h: float, vp: Vector2) -> void:
	if p == null:
		return
	p.custom_minimum_size = Vector2(minf(max_w, vp.x - 24.0), minf(max_h, vp.y - 24.0))

func _on_seal_pressed() -> void:
	if state != ScreenState.PLAYING or paused or board == null or board.pieces_placed < 2:
		return
	AudioManager.play_sfx("seal_stamp", 1.0, 0.0)
	board_view.trigger_seal_stamp()
	_begin_scoring(false)

# ==============================================================================
# HUD 更新
# ==============================================================================

func _recompute_board_and_ui() -> void:
	current_eval = ScoreEngine.evaluate(board, owned_badges, false, GameData.get_texture_score_map())
	board_view.set_state(board, owned_badges, current_eval)
	_refresh_hand_ui()
	_refresh_left_hud()
	_refresh_hint_banner()

func _refresh_hand_ui() -> void:
	current_card.setup_role(current_piece, "current", scissors_active)
	next_card.setup_role(next_piece, "next", false)
	board_view.set_selected_piece(current_piece)
	var can_snip: bool = snips_left > 0 and not current_piece.is_empty() and (current_piece["cells"] as Array).size() >= 2
	btn_scissors.text = "像素剪刀 [C]（剩 %d）%s" % [snips_left, "【剪裁中】" if scissors_active else ""]
	btn_scissors.disabled = not can_snip

func _refresh_left_hud() -> void:
	var ex := _get_current_exhibition()
	var target: int = int(ex["target_score"])
	lbl_day_title.text = String(ex["title"])
	lbl_day_sub.text = "[%s] %s" % [_get_mode_tag(), String(ex["subtitle"])]

	bar_day_progress.max_value = float(target)
	bar_day_progress.value = minf(float(day_score), float(target))
	lbl_day_progress.text = "展覽達標進度：%d / %d 分" % [day_score, target]
	lbl_attempts.text = "剩餘畫作：%d 幅" % attempts_left
	lbl_gold.text = "酬金：%d G" % gold

	var base_s: int = int(current_eval.get("base_score", 0))
	var mult: float = float(current_eval.get("multiplier", 1.0))
	var fin_s: int = int(current_eval.get("final_score", 0))
	lbl_score_formula.text = "%d × %.2f× = %d 分" % [base_s, mult, fin_s]
	lbl_void_summary.text = "封閉留白：%d 個｜異質接縫：%d 段｜已放：%d 片" % [
		int(current_eval.get("valid_void_count", 0)),
		int(current_eval.get("seam_count", 0)),
		board.pieces_placed,
	]

	var has_kintsugi := owned_badges.has("kintsugi_master")
	lbl_cracks.text = "%s：%d / %d" % ["金繼裂脈" if has_kintsugi else "畫作裂痕", board.total_cracks, board.max_cracks]
	if board.total_cracks >= board.max_cracks:
		lbl_cracks.add_theme_color_override("font_color", Color(1.0, 0.35, 0.30))
	elif has_kintsugi:
		lbl_cracks.add_theme_color_override("font_color", Color(1.0, 0.88, 0.42))
	else:
		lbl_cracks.add_theme_color_override("font_color", Color(0.92, 0.85, 0.74))

	btn_seal.disabled = board.pieces_placed < 2
	if board.pieces_placed < 2:
		btn_seal.text = "封框結算（至少放 2 片）"
	elif day_score + fin_s >= target:
		btn_seal.text = "★ 立即封框達標（+%d 分）" % fin_s
	else:
		btn_seal.text = "封框結算（入袋 %d 分）" % fin_s

	_refresh_badge_grid()

func _refresh_badge_grid() -> void:
	for child in badge_grid.get_children():
		child.queue_free()
	for i in range(MAX_BADGES):
		var slot := PanelContainer.new()
		slot.custom_minimum_size = Vector2(92, 68)
		badge_grid.add_child(slot)
		if i < owned_badges.size():
			var bid := owned_badges[i]
			var binfo: Dictionary = GameData.badges_by_id.get(bid, {})
			slot.tooltip_text = "%s\n%s" % [binfo.get("name", bid), binfo.get("desc", "")]
			var vb := VBoxContainer.new()
			vb.alignment = BoxContainer.ALIGNMENT_CENTER
			slot.add_child(vb)
			var ic := TextureRect.new()
			ic.texture = GameData.get_tex(String(binfo.get("icon_path", "")))
			ic.custom_minimum_size = Vector2(28, 28)
			ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			ic.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			vb.add_child(ic)
			var nm := Label.new()
			nm.text = String(binfo.get("name", ""))
			nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			nm.add_theme_font_size_override("font_size", 11)
			vb.add_child(nm)
		else:
			var empty_lbl := Label.new()
			empty_lbl.text = "空槽"
			empty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			empty_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			empty_lbl.add_theme_font_size_override("font_size", 12)
			empty_lbl.add_theme_color_override("font_color", Color(0.45, 0.41, 0.37))
			slot.add_child(empty_lbl)

func _refresh_hint_banner() -> void:
	if scissors_active:
		lbl_hint_banner.text = "✂ 剪刀模式：點擊「當前隨機碎塊」上的青色高亮格即可剪除！"
		lbl_hint_banner.add_theme_color_override("font_color", Color(0.45, 1.0, 0.92))
	elif board.pieces_placed >= 3:
		lbl_hint_banner.text = "第 %d 片起進入加壓高倍區！可封框入袋或硬塞圍出更多留白！" % (board.pieces_placed + 1)
		lbl_hint_banner.add_theme_color_override("font_color", Color(0.98, 0.85, 0.48))
	elif touch_ui_visible or is_portrait:
		lbl_hint_banner.text = "拖曳畫框瞄準落點 → 再點預覽區或按「✓ 確認放置」落子"
		lbl_hint_banner.add_theme_color_override("font_color", Color(0.88, 0.84, 0.76))
	else:
		lbl_hint_banner.text = "左鍵放置｜右鍵或 [R] 旋轉｜[F] 翻轉｜試著圍出封閉的「留白空洞」"
		lbl_hint_banner.add_theme_color_override("font_color", Color(0.88, 0.84, 0.76))

# ==============================================================================
# 逐項算分結算演出
# ==============================================================================

func _begin_scoring(shattered: bool) -> void:
	state = ScreenState.SCORING
	board_view.input_enabled = false
	last_canvas_eval = ScoreEngine.evaluate(board, owned_badges, shattered, GameData.get_texture_score_map())
	var earned: int = int(last_canvas_eval["final_score"])
	day_score += earned
	total_run_score += earned
	if earned > best_canvas_score:
		best_canvas_score = earned
	total_voids_created += int(last_canvas_eval["valid_void_count"])
	attempts_left -= 1

	var ex := _get_current_exhibition()
	var target: int = int(ex["target_score"])
	last_canvas_passed_day = day_score >= target
	last_canvas_early_bonus = 0
	if last_canvas_passed_day:
		var base_reward := int(ex["reward_gold"])
		last_canvas_early_bonus = attempts_left * 2
		gold += base_reward + last_canvas_early_bonus

	# 清空並啟動逐項跳分動畫
	for c in vbox_scoring_steps.get_children():
		c.queue_free()
	lbl_scoring_title.text = "畫作碎裂・緊急估價" if shattered else "落款封框・作品鑑定"
	lbl_scoring_title.add_theme_color_override("font_color", Color(1.0, 0.42, 0.36) if shattered else Color(0.98, 0.86, 0.52))
	lbl_scoring_total.text = "鑑定中..."
	lbl_scoring_status.text = ""
	btn_scoring_next.disabled = true
	scoring_overlay.visible = true

	tally_steps = last_canvas_eval["steps"]
	tally_idx = 0
	tally_timer = 0.25
	tally_running = true

func _reveal_next_tally_step() -> void:
	if tally_idx >= tally_steps.size():
		tally_running = false
		_finish_scoring_display()
		return
	var st: Dictionary = tally_steps[tally_idx]
	var row := HBoxContainer.new()
	var l_name := Label.new()
	l_name.text = String(st["label"])
	l_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var l_val := Label.new()
	l_val.text = String(st["value_text"])
	l_val.add_theme_font_size_override("font_size", 17)
	match String(st["kind"]):
		"base":
			l_val.add_theme_color_override("font_color", Color(0.65, 0.92, 1.0))
		"mult":
			l_val.add_theme_color_override("font_color", Color(0.45, 1.0, 0.86))
		"xmult":
			l_val.add_theme_color_override("font_color", Color(1.0, 0.85, 0.35))
		"penalty":
			l_val.add_theme_color_override("font_color", Color(1.0, 0.42, 0.38))
		"total":
			l_val.add_theme_color_override("font_color", Color(1.0, 0.92, 0.52))
	row.add_child(l_name)
	row.add_child(l_val)
	vbox_scoring_steps.add_child(row)

	var pitch := 1.0 + float(tally_idx) * 0.09
	AudioManager.play_sfx("score_tick", pitch, -3.0)
	tally_idx += 1
	tally_timer = 0.22

func _finish_scoring_display() -> void:
	var ex := _get_current_exhibition()
	var target: int = int(ex["target_score"])
	var earned: int = int(last_canvas_eval["final_score"])
	lbl_scoring_total.text = "本幅得分：%d 分（展覽累計 %d / %d）" % [earned, day_score, target]

	if last_canvas_passed_day:
		AudioManager.play_sfx("win", 1.0)
		var reward := int(ex["reward_gold"])
		var bonus_txt := " ＋ 早收獎金 %d G" % last_canvas_early_bonus if last_canvas_early_bonus > 0 else ""
		if current_day_idx >= GameData.exhibitions.size() - 1:
			lbl_scoring_status.text = "恭喜征服全部 7 日展覽，成為傳奇留白拼貼師！"
			btn_scoring_next.text = "查看終極展覽榮譽"
		else:
			lbl_scoring_status.text = "展覽達標！獲得收藏家酬金 %d G%s" % [reward, bonus_txt]
			btn_scoring_next.text = "前往藝廊商店"
		lbl_scoring_status.add_theme_color_override("font_color", Color(0.55, 1.0, 0.72))
	elif attempts_left > 0:
		lbl_scoring_status.text = "距離達標還差 %d 分，你還有 %d 幅畫作機會！" % [target - day_score, attempts_left]
		lbl_scoring_status.add_theme_color_override("font_color", Color(0.98, 0.86, 0.52))
		btn_scoring_next.text = "開始繪製下一幅畫"
	else:
		AudioManager.play_sfx("lose", 1.0)
		lbl_scoring_status.text = "未能達到本展覽日門檻，展覽遺憾落幕..."
		lbl_scoring_status.add_theme_color_override("font_color", Color(1.0, 0.45, 0.40))
		btn_scoring_next.text = "查看本局結算"

	btn_scoring_next.disabled = false

func _on_scoring_continue() -> void:
	scoring_overlay.visible = false
	if last_canvas_passed_day:
		if current_day_idx >= GameData.exhibitions.size() - 1:
			_show_end_run(true)
		else:
			_open_shop()
	elif attempts_left > 0:
		_start_new_canvas()
	else:
		_show_end_run(false)

# ==============================================================================
# 藝廊商店系統
# ==============================================================================

func _open_shop() -> void:
	state = ScreenState.SHOP
	_hide_all_layers()
	shop_layer.visible = true
	_roll_shop_inventory()
	_refresh_shop_ui()

func _roll_shop_inventory() -> void:
	shop_badges.clear()
	var pool: Array = []
	for b in GameData.badges_list:
		if not owned_badges.has(b["id"]):
			pool.append(b)
	pool.shuffle()
	for i in range(mini(3, pool.size())):
		shop_badges.append({"data": pool[i], "sold": false})

	shop_pieces.clear()
	var rare_shapes := GameData.get_rare_shapes()
	var all_shapes := GameData.shapes_list
	var common_tex := GameData.get_common_textures()
	for i in range(2):
		var s: Dictionary = rare_shapes[randi() % rare_shapes.size()] if (i == 0 and not rare_shapes.is_empty()) else all_shapes[randi() % all_shapes.size()]
		var tid := "gold_foil" if (i == 1 or randf() < 0.45) else String(common_tex[randi() % common_tex.size()]["id"])
		var piece := GameData.make_custom_piece(s, tid)
		var cost := 4 if tid == "gold_foil" else 3
		shop_pieces.append({"piece": piece, "cost": cost, "sold": false})

func _refresh_shop_ui() -> void:
	lbl_shop_header.text = "藝廊黑市商店  ｜  持有酬金：%d G" % gold
	lbl_shop_owned.text = "已裝備徽章：%d / %d 枚  ｜  稀有隨機池加權：%d 片" % [owned_badges.size(), MAX_BADGES, bonus_pieces.size()]
	btn_reroll.disabled = gold < REROLL_COST

	for c in hbox_shop_badges.get_children():
		c.queue_free()
	for i in range(shop_badges.size()):
		var item: Dictionary = shop_badges[i]
		var b: Dictionary = item["data"]
		var card := PanelContainer.new()
		card.custom_minimum_size = Vector2(270, 175)
		hbox_shop_badges.add_child(card)
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 6)
		card.add_child(v)

		var top_r := HBoxContainer.new()
		v.add_child(top_r)
		var ic := TextureRect.new()
		ic.texture = GameData.get_tex(String(b["icon_path"]))
		ic.custom_minimum_size = Vector2(36, 36)
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		top_r.add_child(ic)
		var nm := Label.new()
		nm.text = String(b["name"])
		nm.add_theme_font_size_override("font_size", 18)
		nm.add_theme_color_override("font_color", Color(0.98, 0.86, 0.52))
		top_r.add_child(nm)

		var desc := Label.new()
		desc.text = String(b["desc"])
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc.size_flags_vertical = Control.SIZE_EXPAND_FILL
		desc.add_theme_font_size_override("font_size", 13)
		v.add_child(desc)

		var btn := Button.new()
		var cost := int(b["cost"])
		if bool(item["sold"]):
			btn.text = "已購入"
			btn.disabled = true
		elif owned_badges.size() >= MAX_BADGES:
			btn.text = "徽章槽已滿"
			btn.disabled = true
		else:
			btn.text = "購買徽章（%d G）" % cost
			btn.disabled = gold < cost
			var idx_cap := i
			btn.pressed.connect(func(): _buy_shop_badge(idx_cap))
		v.add_child(btn)

	for c in hbox_shop_pieces.get_children():
		c.queue_free()
	for i in range(shop_pieces.size()):
		var item: Dictionary = shop_pieces[i]
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 6)
		hbox_shop_pieces.add_child(box)

		var pv := PieceCardView.new()
		pv.setup_role(item["piece"], "shop", false)
		box.add_child(pv)

		var btn := Button.new()
		var cost := int(item["cost"])
		if bool(item["sold"]):
			btn.text = "已加入隨機池"
			btn.disabled = true
		else:
			btn.text = "加入隨機池（%d G）" % cost
			btn.disabled = gold < cost
			var idx_cap := i
			btn.pressed.connect(func(): _buy_shop_piece(idx_cap))
		box.add_child(btn)

func _buy_shop_badge(idx: int) -> void:
	var item: Dictionary = shop_badges[idx]
	var b: Dictionary = item["data"]
	var cost := int(b["cost"])
	if bool(item["sold"]) or gold < cost or owned_badges.size() >= MAX_BADGES:
		return
	gold -= cost
	owned_badges.append(String(b["id"]))
	item["sold"] = true
	AudioManager.play_sfx("buy", 1.0)
	_refresh_shop_ui()

func _buy_shop_piece(idx: int) -> void:
	var item: Dictionary = shop_pieces[idx]
	var cost := int(item["cost"])
	if bool(item["sold"]) or gold < cost:
		return
	gold -= cost
	bonus_pieces.append(_clone_piece(item["piece"]))
	item["sold"] = true
	AudioManager.play_sfx("buy", 1.15)
	_refresh_shop_ui()

func _on_shop_reroll() -> void:
	if gold < REROLL_COST:
		return
	gold -= REROLL_COST
	AudioManager.play_sfx("rotate", 0.9)
	_roll_shop_inventory()
	_refresh_shop_ui()

func _advance_to_next_day() -> void:
	current_day_idx += 1
	_start_exhibition_day()

# ==============================================================================
# 暫停、靜音與結局畫面
# ==============================================================================

func _toggle_pause() -> void:
	paused = not paused
	pause_overlay.visible = paused
	if board_view != null:
		board_view.input_enabled = not paused and state == ScreenState.PLAYING

func _toggle_mute() -> void:
	AudioManager.set_muted(not AudioManager.muted)
	btn_mute.text = "音效：關" if AudioManager.muted else "音效：開"

func _toggle_fullscreen() -> void:
	var mode := DisplayServer.window_get_mode()
	if mode == DisplayServer.WINDOW_MODE_FULLSCREEN or mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)

func _show_end_run(victory: bool) -> void:
	state = ScreenState.END_RUN
	_hide_all_layers()
	end_overlay.visible = true

	var reached_day := current_day_idx + 1
	GameData.record_run_result(total_run_score, reached_day)

	if victory:
		lbl_end_title.text = "★ 展覽圓滿大捷！ ★"
		lbl_end_title.add_theme_color_override("font_color", Color(1.0, 0.88, 0.45))
	else:
		lbl_end_title.text = "展覽遺憾落幕"
		lbl_end_title.add_theme_color_override("font_color", Color(0.95, 0.52, 0.46))

	var badge_names: PackedStringArray = []
	for bid in owned_badges:
		badge_names.append(String(GameData.badges_by_id.get(bid, {}).get("name", bid)))
	var badge_str := "、".join(badge_names) if not badge_names.is_empty() else "無"

	lbl_end_stats.text = """遊玩模式：%s
抵達展覽日：第 %d / %d 日
本局累積總分：%d 分（歷史最佳：%d 分）
單幅最高估值：%d 分
累計圍出封閉留白：%d 個
本局徽章流派：%s""" % [
		_get_mode_tag(),
		reached_day,
		GameData.exhibitions.size(),
		total_run_score,
		GameData.best_score,
		best_canvas_score,
		total_voids_created,
		badge_str,
	]
