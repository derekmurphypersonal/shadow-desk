extends Node
## Autoload singleton: owns the current GameState and is the only place the UI mutates it.

signal state_changed
signal selection_changed(iso: String)
signal message(text: String)
signal game_ended
signal guidance_go(item: Dictionary)
signal focus_country(iso: String)
signal hotline_requested(index: int)               # a diary hotline item: the interface runs the call                  # select a country and centre the map on it
signal action_done(iso: String, chips: Array)      # what an action or engagement changed, for the map and top bar

const SAVE_DIR := "user://saves"

var map_data: Dictionary = {}
var state: GameState
var events: Array = []
var selected: String = ""
var highlight: Dictionary = {}       # {iso, action}: an option the guidance panel pointed at


func _ready() -> void:
	map_data = ScenarioLoader.load_map()
	Settings.changed.connect(func():
		if state != null:
			state.auto_minor = bool(Settings.get_value("cabinet_minor")))


func new_game(scenario_id: String, agenda: String, elections: bool, seed_value: int = -1, difficulty: String = "normal", persona: String = "statesman", guided: bool = false) -> void:
	if seed_value < 0:
		seed_value = randi()
	state = ScenarioLoader.new_game(scenario_id, agenda, elections, seed_value, map_data, difficulty, persona, guided)
	state.auto_minor = bool(Settings.get_value("cabinet_minor"))
	events = ScenarioLoader.load_events(scenario_id)
	# Events dated to the opening month fire immediately.
	Events.check(state, events, map_data)
	selected = ""
	state_changed.emit()
	selection_changed.emit("")


func has_game() -> bool:
	return state != null


func select(iso: String) -> void:
	if state == null:
		return
	selected = iso
	selection_changed.emit(iso)


func show_country(iso: String) -> void:
	select(iso)
	focus_country.emit(iso)


func end_month() -> void:
	if state == null or state.game_over:
		return
	if not state.pending.is_empty():
		message.emit("Answer the open briefing first.")
		return
	Simulation.tick(state, map_data, events)
	if state.game_over:
		delete_save()
	else:
		save_game("slot1", true)
	state_changed.emit()
	if state.game_over:
		game_ended.emit()


func power_move(id: String) -> void:
	if state == null:
		return
	var check := Power.available(state, id)
	if not check["ok"]:
		message.emit(check["reason"])
		return
	message.emit(Power.perform(state, id))
	state_changed.emit()
	if state.game_over:
		game_ended.emit()


func do_action(id: String) -> void:
	do_action_on(selected, id)


func open_everything() -> void:
	if state != null:
		Unlocks.open_all(state)
		message.emit("Everything is open.")
		state_changed.emit()


func do_action_on(iso: String, id: String) -> void:
	if state == null or iso == "":
		return
	var check := Actions.available(state, iso, id)
	if not check["ok"]:
		message.emit(check["reason"])
		return
	var before := Report.snapshot(state, iso)
	var msg := Actions.perform(state, iso, id, map_data)
	var chips := Report.diff(state, before, Report.snapshot(state, iso), 4)
	message.emit(msg)
	action_done.emit(iso, chips)
	state_changed.emit()
	if state.game_over:
		game_ended.emit()


## Keep a diary engagement. Returns true if it happened. A hotline item opens a conversation
## first (the interface calls finish_hotline when the President hangs up).
func attend(index: int, direct: bool = false) -> bool:
	if state == null or state.game_over:
		return false
	var check := Diary.available(state, index)
	if not check["ok"]:
		message.emit(check["reason"])
		return false
	if not direct and String(Diary.items(state)[index]["kind"]) == "hotline":
		hotline_requested.emit(index)
		return true
	var iso := String(Diary.items(state)[index]["iso"])
	var before := Report.snapshot(state, iso)
	var msg := Diary.attend(state, index, map_data)
	action_done.emit(iso, Report.diff(state, before, Report.snapshot(state, iso), 4))
	message.emit(msg)
	state_changed.emit()
	return true


func finish_hotline(index: int, result: String) -> void:
	if state == null:
		return
	Diary.items(state)[index]["result"] = result
	attend(index, true)


func stop_op(iso: String, type: String) -> void:
	if state == null:
		return
	message.emit(Actions.stop_op(state, iso, type))
	state_changed.emit()


## End months until something needs the President: a briefing, an election, big news, or max months.
## Returns the first turn skipped so the UI can show one combined digest.
func fast_forward(max_months: int = 6) -> int:
	if state == null or state.game_over or not state.pending.is_empty():
		return -1
	var first := state.turn + 1
	for i in max_months:
		Simulation.tick(state, map_data, events)
		if state.game_over or not state.pending.is_empty():
			break
		if not state.last_election.is_empty() and int(state.last_election.get("turn", -1)) == state.turn:
			break
		var big := false
		for m in state.turn_headlines():
			if GameState.is_big_news(m):
				big = true
		if big:
			break
	if state.game_over:
		delete_save()
	else:
		save_game("slot1", true)
	state_changed.emit()
	if state.game_over:
		game_ended.emit()
	return first


func choose(index: int) -> void:
	if state == null:
		return
	Events.resolve(state, index, map_data)
	state_changed.emit()


func set_budget(line: String, value: float) -> void:
	if state == null:
		return
	state.us["budget"][line] = value
	state_changed.emit()


func delete_save(slot: String = "slot1") -> void:
	var path := "%s/%s.json" % [SAVE_DIR, slot]
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)


func save_game(slot: String = "slot1", quiet: bool = false) -> bool:
	if state == null:
		return false
	DirAccess.make_dir_recursive_absolute(SAVE_DIR)
	var f := FileAccess.open("%s/%s.json" % [SAVE_DIR, slot], FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(state.to_dict()))
	if not quiet:
		message.emit("Game saved.")
	return true


const LIBRARY_PATH := "user://library.json"


func load_library() -> Dictionary:
	if not FileAccess.file_exists(LIBRARY_PATH):
		return {"runs": [], "achievements": {}}
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(LIBRARY_PATH))
	if not d is Dictionary:
		return {"runs": [], "achievements": {}}
	if not d.has("runs"):
		d["runs"] = []
	if not d.has("achievements"):
		d["achievements"] = {}
	return d


## File the finished presidency in the Presidential Library. Returns achievements newly unlocked.
func record_presidency() -> Array:
	if state == null or not state.game_over or state.stats.get("recorded", false):
		return []
	state.stats["recorded"] = true
	var lib := load_library()
	var earned := state.earned_achievements()
	var fresh: Array = []
	var today := Time.get_date_string_from_system()
	for a in earned:
		if not lib["achievements"].has(a[0]):
			lib["achievements"][a[0]] = today
			fresh.append(a)
	lib["runs"].append({"played": today, "scenario": state.scenario.get("name", ""), "agenda": state.agenda,
		"difficulty": state.difficulty, "grade": state.grade(), "score": int(state.agenda_score()),
		"ending": state.ending, "months": state.turn, "until": state.date_string(),
		"approval": int(state.us["approval"]), "achievements": earned.map(func(a): return a[0])})
	var f := FileAccess.open(LIBRARY_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(lib))
	return fresh


func has_save(slot: String = "slot1") -> bool:
	return FileAccess.file_exists("%s/%s.json" % [SAVE_DIR, slot])


func load_game(slot: String = "slot1") -> bool:
	var path := "%s/%s.json" % [SAVE_DIR, slot]
	if not FileAccess.file_exists(path):
		return false
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not d is Dictionary:
		return false
	state = GameState.from_dict(d, map_data)
	state.auto_minor = bool(Settings.get_value("cabinet_minor"))
	events = ScenarioLoader.load_events(state.scenario["id"])
	# Saves from before 1.5 have no diary: give this month one.
	if not state.us.has("diary"):
		Diary.roll(state, map_data)
	# Before 1.8 the diary offered courtesy calls; an envoy does that job now.
	for it in Diary.items(state):
		if it["kind"] == "call":
			it["kind"] = "envoy"
			it["title"] = String(it["title"]).replace("Call the leader of", "Send an envoy to")
	selected = ""
	state_changed.emit()
	selection_changed.emit("")
	message.emit("Game loaded.")
	return true
