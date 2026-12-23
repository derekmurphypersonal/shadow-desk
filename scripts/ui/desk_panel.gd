class_name DeskPanel
extends ScrollContainer
## "The Desk": the one place to look. How you are doing, your goals, and one list of moves.
## Everything shown comes from Outlook, Mandates and Moves (scripts/sim); this only draws it.

const LOOK_FIRST := ["strike", "op_air", "op_invade", "coup", "assassinate"]   # too big for one click

var _box: VBoxContainer
static var _more := false
static var _running := false


func _ready() -> void:
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_box = VBoxContainer.new()
	_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_box.add_theme_constant_override("separation", 8)
	add_child(_box)
	Game.state_changed.connect(refresh)
	refresh()


func refresh() -> void:
	var keep := scroll_vertical
	UITheme.clear(_box)
	if not Game.has_game():
		return
	var s := Game.state
	_new_system(s)
	_outlook(s)
	_goals(s)
	_moves(s)
	_operations(s)
	_next_system(s)
	await get_tree().process_frame
	scroll_vertical = keep


func _head(text: String, right: Control = null) -> void:
	var h := HBoxContainer.new()
	var l := UITheme.caps(text)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(l)
	if right:
		h.add_child(right)
	_box.add_child(h)


## A system that opened this month: what it is, in two sentences.
func _new_system(s: GameState) -> void:
	var id := Unlocks.fresh(s)
	if id == "":
		return
	var def: Dictionary = Unlocks.SYSTEMS[id]
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UITheme.box(Color(UITheme.ACCENT, 0.12), UITheme.ACCENT, 8, 12))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 3)
	v.add_child(UITheme.bold("New this month: %s" % def["name"], 14, UITheme.ACCENT))
	v.add_child(UITheme.wrap(UITheme.label(String(def["text"]), 13)))
	p.add_child(v)
	_box.add_child(p)


func _outlook(s: GameState) -> void:
	var e := Outlook.election(s)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 1)
	v.add_child(UITheme.heading(String(e["text"]), 24, UITheme.TEXT if e["tone"] == "neutral" else UITheme.tone(String(e["tone"]))))
	v.add_child(UITheme.wrap(UITheme.label(String(e["detail"]), 12, UITheme.MUTED)))
	row.add_child(v)
	var gv := VBoxContainer.new()
	gv.add_theme_constant_override("separation", -2)
	gv.tooltip_text = "The grade history would give you if you left office today. Goals, peace deals, approval and your agenda raise it."
	var g := UITheme.heading(Outlook.grade(s), 30, UITheme.ACCENT)
	g.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	gv.add_child(g)
	gv.add_child(UITheme.label("grade so far", 10, UITheme.MUTED))
	row.add_child(gv)
	_box.add_child(row)
	var last := Outlook.last_month(s)
	if last != "":
		_box.add_child(UITheme.wrap(UITheme.label("Last month: " + last, 12, UITheme.TEXT)))


func _goals(s: GameState) -> void:
	if s.mandates.is_empty():
		return
	_head("Your goals this term")
	for m in s.mandates:
		var st := String(m["status"])
		var hold := String(m["kind"]) in ["protect", "deficit"]
		var pr := Mandates.progress(s, m)
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size.y = 30
		b.tooltip_text = String(m["desc"])
		b.add_theme_stylebox_override("normal", UITheme.box(Color(1, 1, 1, 0.03), Color(1, 1, 1, 0.06), 6, 6))
		b.add_theme_stylebox_override("hover", UITheme.box(Color(UITheme.ACCENT, 0.1), Color(UITheme.ACCENT, 0.5), 6, 6))
		b.add_theme_stylebox_override("pressed", UITheme.box(Color(UITheme.ACCENT, 0.16), UITheme.ACCENT, 6, 6))
		var h := HBoxContainer.new()
		h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		h.offset_left = 10
		h.offset_right = -10
		h.add_theme_constant_override("separation", 10)
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var t := UITheme.bold(String(m["title"]), 13, UITheme.GOOD if st == "done" else (UITheme.MUTED if st == "failed" else UITheme.TEXT))
		t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		t.clip_text = true
		h.add_child(t)
		var word := "%d%%" % int(pr * 100.0)
		var col: Color = UITheme.ACCENT
		if st == "done":
			word = "Done"
			col = UITheme.GOOD
		elif st == "failed":
			word = "Missed"
			col = UITheme.MUTED
		elif hold:
			word = "On track" if pr >= 1.0 else "At risk"
			col = UITheme.GOOD if pr >= 1.0 else UITheme.BAD
		else:
			var bar := UITheme.bar(pr * 100.0, 100.0, UITheme.ACCENT, 7)
			bar.size_flags_horizontal = Control.SIZE_SHRINK_END
			bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			bar.custom_minimum_size.x = 90
			bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
			h.add_child(bar)
		var w := UITheme.bold(word, 12, col)
		w.custom_minimum_size.x = 54
		w.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		h.add_child(w)
		b.add_child(h)
		var iso := String(m.get("iso", ""))
		if iso != "":
			b.pressed.connect(Game.show_country.bind(iso))
		_box.add_child(b)


func _moves(s: GameState) -> void:
	var left := Diary.slots_left(s)
	var right := HBoxContainer.new()
	right.add_child(UITheme.bold("%d move%s left" % [left, "" if left == 1 else "s"], 12, UITheme.TEXT))
	for i in Diary.SLOTS:
		var pip := Panel.new()
		pip.custom_minimum_size = Vector2(13, 13)
		pip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		pip.add_theme_stylebox_override("panel", UITheme.box(UITheme.ACCENT if i < left else Color(0, 0, 0, 0), UITheme.ACCENT if i < left else UITheme.LINE, 3, 0))
		right.add_child(pip)
	_head("Your moves", right)
	for line in Moves.done(s):
		_box.add_child(UITheme.wrap(UITheme.label("✓ " + line, 12, UITheme.GOOD)))
	var all := Moves.suggest(s, Game.map_data, 12)
	if left == 0:
		_box.add_child(UITheme.wrap(UITheme.bold("Your month is full. Press End month to see what happens.", 13)))
	var show := all.size() if _more else 4
	for m in all.slice(0, show):
		_box.add_child(_move_row(s, m))
	if left > 0:
		if all.size() > 4:
			var b := UITheme.button("Fewer ideas" if _more else "More ideas (%d)" % (all.size() - 4))
			b.flat = true
			b.add_theme_color_override("font_color", UITheme.MUTED)
			b.pressed.connect(func():
				_more = not _more
				refresh())
			_box.add_child(b)
		_box.add_child(UITheme.wrap(UITheme.label("Or click any country on the map to choose your own move.", 11, UITheme.MUTED)))


func _move_row(s: GameState, m: Dictionary) -> Control:
	var card := PanelContainer.new()
	card.tooltip_text = String(m["tip"])
	card.add_theme_stylebox_override("panel", UITheme.box(UITheme.PANEL_2, UITheme.LINE, 7, 9))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	card.add_child(h)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 1)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(UITheme.wrap(UITheme.bold(String(m["title"]), 14)))
	var why := String(m["why"])
	var wc: Color = UITheme.BAD if why.begins_with("Crisis") else (UITheme.ACCENT if why.begins_with("Goal") else UITheme.MUTED)
	v.add_child(UITheme.wrap(UITheme.label(why, 11, wc)))
	v.add_child(UITheme.wrap(UITheme.label(String(m["gain"]), 11, UITheme.MUTED)))
	h.add_child(v)
	var act := String(m["action"])
	var look: bool = act in LOOK_FIRST
	var text := "Do it"
	if m["type"] == "tab":
		text = "Open"
	elif look:
		text = "Look"
	elif int(m["moves"]) == 2:
		text = "Do it (2)"
	if int(m["pc"]) > 0:
		text += "\n%d capital" % int(m["pc"])
	var b := UITheme.button(text)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.custom_minimum_size.x = 84
	b.pressed.connect(_do.bind(m, look))
	h.add_child(b)
	return card


func _do(m: Dictionary, look: bool) -> void:
	Audio.sfx("click")
	if m["type"] == "diary":
		Game.attend(int(m["index"]))
	elif m["type"] == "action" and not look:
		Game.do_action_on(String(m["iso"]), String(m["action"]))
	else:
		Game.guidance_go.emit(m)


func _operations(s: GameState) -> void:
	var ops: Array = s.us.get("ops", [])
	var troops: Dictionary = s.us["troops"]
	var n := ops.size() + troops.size()
	if n == 0:
		return
	var f := UITheme.button("Already running (%d)  %s" % [n, "▾" if _running else "▸"])
	f.alignment = HORIZONTAL_ALIGNMENT_LEFT
	f.pressed.connect(func():
		_running = not _running
		refresh())
	_box.add_child(f)
	if not _running:
		return
	for op in ops:
		var b := UITheme.button("%s · %s" % [Actions.OP_NAMES[op["type"]], s.c(op["iso"]).get("name", op["iso"])], CountryPanel.OP_ICONS.get(op["type"], "score"))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.pressed.connect(Game.show_country.bind(String(op["iso"])))
		_box.add_child(b)
	for iso in troops:
		var b := UITheme.button("US troops · %s" % s.c(iso).get("name", iso), "military")
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.pressed.connect(Game.show_country.bind(String(iso)))
		_box.add_child(b)


func _next_system(s: GameState) -> void:
	var id := Unlocks.next_id(s)
	if id == "":
		return
	var h := HBoxContainer.new()
	var m := Unlocks.months_to_next(s)
	var l := UITheme.label("Opens next: %s, in %d month%s" % [String(Unlocks.SYSTEMS[id]["name"]).to_lower().replace("cia", "CIA"), m, "" if m == 1 else "s"], 11, UITheme.MUTED)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(l)
	var b := UITheme.button("Open everything")
	b.flat = true
	b.add_theme_font_size_override("font_size", 11)
	b.add_theme_color_override("font_color", UITheme.MUTED)
	b.tooltip_text = "Skip the gradual start and show every option, figure and tab now."
	b.pressed.connect(Game.open_everything)
	h.add_child(b)
	_box.add_child(h)


static func crisis_card(s: GameState, c: Dictionary, detail: bool) -> Control:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UITheme.box(Color(UITheme.BAD, 0.09), Color(UITheme.BAD, 0.6), 8, 8))
	p.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	p.gui_input.connect(func(e):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			Audio.sfx("click")
			Game.show_country(String(c["iso"])))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 3)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(v)
	var t := UITheme.bold(String(c["title"]), 13)
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(t)
	var steps := HBoxContainer.new()
	steps.add_theme_constant_override("separation", 4)
	steps.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for i in 3:
		var pip := Panel.new()
		pip.custom_minimum_size = Vector2(0, 5)
		pip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pip.add_theme_stylebox_override("panel", UITheme.box(UITheme.BAD if i < Crises.stage(c) else UITheme.LINE, Color(0, 0, 0, 0), 3, 0))
		steps.add_child(pip)
	v.add_child(steps)
	var left := Crises.months_left(c)
	var hw := Crises.hand_word(c)
	var hc: Color = UITheme.BAD if hw == "weak" else (UITheme.WARN if hw == "even" else UITheme.GOOD)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := UITheme.label("Stage %d of 3 · %d month%s left" % [Crises.stage(c), left, "" if left == 1 else "s"], 11, UITheme.MUTED)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(l)
	row.add_child(UITheme.bold("Your hand: %s (%d%%)" % [hw, int(c["hand"])], 11, hc))
	v.add_child(row)
	if detail:
		var h := UITheme.wrap(UITheme.label(Crises.helps_text(s, c), 11, UITheme.MUTED))
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(h)
	return p
