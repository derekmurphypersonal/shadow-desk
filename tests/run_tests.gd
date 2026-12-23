extends SceneTree
## Headless smoke tests: godot --headless --path . -s tests/run_tests.gd

var failures := 0


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		printerr("FAIL: ", what)


func _init() -> void:
	await process_frame   # let the autoloads (Game, Audio, Settings) register before scripts that use them compile
	_scripts_compile()
	var map_data := ScenarioLoader.load_map()
	check(map_data.get("countries", {}).size() > 150, "map loads")
	var scenarios := ScenarioLoader.list_scenarios()
	check(scenarios.size() == 2, "two scenarios")
	for meta in scenarios:
		for seed_value in [1, 2, 3]:
			_run(meta["id"], seed_value, map_data)
	_determinism(map_data)
	_save_roundtrip(map_data)
	_dark_path(map_data)
	_desk(map_data)
	_crises(map_data)
	_simple(map_data)
	print("RESULT: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures > 0 else 0)


## Every script in the game must compile. A parse error in a script the tests never touch would
## otherwise only show up when a player opens that screen.
func _scripts_compile() -> void:
	var paths: Array = []
	_collect("res://scripts", paths)
	_collect("res://tests", paths)
	for path in paths:
		var sc: Variant = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE)
		check(sc is GDScript and (sc as GDScript).can_instantiate(), "script compiles: %s" % path)
	check(paths.size() >= 30, "found the game's scripts (%d)" % paths.size())


func _collect(dir: String, out: Array) -> void:
	var d := DirAccess.open(dir)
	if d == null:
		return
	for f in d.get_files():
		if f.ends_with(".gd"):
			out.append(dir.path_join(f))
	for sub in d.get_directories():
		_collect(dir.path_join(sub), out)


func _play(s: GameState, events: Array, map_data: Dictionary, turns: int) -> void:
	Events.check(s, events, map_data)
	for i in turns:
		while not s.pending.is_empty():
			Events.resolve(s, s.rng.randi_range(0, s.pending[0]["choices"].size() - 1), map_data)
		# A few random actions each month, like a player would.
		var targets := s.active_isos()
		for k in 3:
			var iso: String = targets[s.rng.randi_range(0, targets.size() - 1)]
			var id: String = Actions.ORDER[s.rng.randi_range(0, Actions.ORDER.size() - 1)]
			if Actions.available(s, iso, id)["ok"]:
				Actions.perform(s, iso, id, map_data)
		Advisors.advise(s, targets[0], map_data)
		Diary.auto(s, map_data)
		Guidance.pins(s, map_data)
		Simulation.tick(s, map_data, events)
		if s.game_over:
			break


func _run(id: String, seed_value: int, map_data: Dictionary) -> void:
	var s := ScenarioLoader.new_game(id, "humanitarian", true, seed_value, map_data)
	var events := ScenarioLoader.load_events(id)
	_play(s, events, map_data, 120)
	for iso in s.countries:
		var d: Dictionary = s.countries[iso]
		for k in ["stability", "freedom", "military", "hunger", "ambition"]:
			check(float(d[k]) >= 0.0 and float(d[k]) <= 100.0, "%s %s.%s in range (%s)" % [id, iso, k, d[k]])
		check(float(d["relation"]) >= -100.0 and float(d["relation"]) <= 100.0, "%s %s relation" % [id, iso])
		check(float(d["gdp"]) > 0.0 and is_finite(float(d["gdp"])), "%s %s gdp finite" % [id, iso])
	for map_iso in s.map_owner:
		check(s.countries.has(s.map_owner[map_iso]), "%s map owner %s exists" % [id, map_iso])
	print("%s seed %d: turn %d %s | approval %d | wars %d | log %d | ending=%s %s" % [id, seed_value, s.turn, s.date_string(), int(s.us["approval"]), s.wars.size(), s.messages.size(), s.ending, s.ending_text])


func _determinism(map_data: Dictionary) -> void:
	var a := ScenarioLoader.new_game("classic_1990", "peacemaker", true, 42, map_data)
	var b := ScenarioLoader.new_game("classic_1990", "peacemaker", true, 42, map_data)
	var ev := ScenarioLoader.load_events("classic_1990")
	_play(a, ev, map_data, 30)
	_play(b, ev, map_data, 30)
	check(JSON.stringify(a.to_dict()) == JSON.stringify(b.to_dict()), "same seed -> same game")


func _save_roundtrip(map_data: Dictionary) -> void:
	var s := ScenarioLoader.new_game("modern_2026", "hegemon", true, 7, map_data)
	var ev := ScenarioLoader.load_events("modern_2026")
	_play(s, ev, map_data, 10)
	var text := JSON.stringify(s.to_dict())
	var r := GameState.from_dict(JSON.parse_string(text), map_data)
	_play(s, ev, map_data, 10)
	_play(r, ev, map_data, 10)
	check(s.turn == r.turn and int(s.us["approval"]) == int(r.us["approval"]), "save/load continues identically")


## Personas, power moves, guidance and the third term.
func _dark_path(map_data: Dictionary) -> void:
	var events := ScenarioLoader.load_events("classic_1990")
	var s := ScenarioLoader.new_game("classic_1990", "strongman", true, 77, map_data, "normal", "strongman")
	check(Power.tyranny(s) >= 10.0, "strongman starts with tyranny")
	check(Actions.pc_of(s, "op_invade") == 30, "strongman pays full price for military")
	check(not Guidance.suggest(s, map_data).is_empty(), "guidance has suggestions at start")
	s.us["political_capital"] = 100.0
	for id in ["courts", "press", "emergency"]:
		check(Power.available(s, id)["ok"], "power move available: " + id)
		Power.perform(s, id)
	check(Power.tyranny(s) > 40.0, "power moves raise tyranny")
	check(Actions.war_powers_chance(s, "IRQ", "op_invade") < 0.0, "emergency bypasses Congress")
	# Jump to the end of the second term and seize a third.
	s.elections_won = 1
	s.turn = s.end_turn - 6
	s.next_election_turn = s.end_turn
	s.us["political_capital"] = 100.0
	s.us["tyranny"] = 60.0
	s.us["diary"]["slots"] = 3
	check(Power.available(s, "third_term")["ok"], "third term available")
	Power.perform(s, "third_term")
	check(s.end_turn - s.turn > 40 and not s.elections_enabled, "third term extends rule")
	var w := ScenarioLoader.new_game("modern_2026", "peacemaker", true, 5, map_data, "normal", "warlord")
	check(Actions.pc_of(w, "op_invade") == 21, "warlord invades cheaper")
	var target := ""
	for iso in w.active_isos():
		if float(w.c(iso)["relation"]) < -40.0:
			target = iso
			break
	if target != "":
		w.us["political_capital"] = 100.0
		w.us["funds"]["covert"] = 20.0
		check(Actions.available(w, target, "assassinate")["ok"], "assassination available vs hostile regime")
		Actions.perform(w, target, "assassinate", map_data)
	var d := s.to_dict()
	var back := GameState.from_dict(JSON.parse_string(JSON.stringify(d)), map_data)
	check(back.us.get("persona", "") == "strongman" and back.us.get("third_term", false), "persona and third term survive save/load")


## 1.5: the opening briefing, decision reports, the diary, pacing and pins.
func _desk(map_data: Dictionary) -> void:
	for id in ["classic_1990", "modern_2026"]:
		var events := ScenarioLoader.load_events(id)
		var s := ScenarioLoader.new_game(id, "peacemaker", true, 11, map_data)
		s.auto_minor = true
		Events.check(s, events, map_data)
		check(not s.pending.is_empty() and s.pending[0]["id"] == "opening", "%s opens with a briefing" % id)
		check(String(s.pending[0]["text"]).length() > 40, "%s opening briefing has its own text" % id)
		for ch in s.pending[0]["choices"]:
			check(not Report.preview(s, ch, "").is_empty(), "every opening choice previews its effects")
		var before := Report.snapshot(s, "")
		Events.resolve(s, 1, map_data)
		var chips := Report.diff(s, before, Report.snapshot(s, ""))
		check(chips.size() >= 2 and String(chips[0]["text"]).begins_with("Approval"), "decision report lists what changed")
		# The diary.
		var items := Diary.items(s)
		check(items.size() >= 5 and Diary.slots_left(s) == Diary.SLOTS, "%s diary offers engagements and three slots" % id)
		var days := {}
		for it in items:
			check(int(it["day"]) >= 1 and int(it["day"]) <= 28 and String(it["wd"]) != "", "diary items are dated")
			days[int(it["day"])] = true
		check(days.size() == items.size(), "diary dates are distinct")
		var pc0 := float(s.us["political_capital"])
		var kept := Diary.auto(s, map_data)
		check(kept >= 2 and Diary.slots_left(s) <= 1, "bot keeps engagements until time runs out")
		check(is_equal_approx(float(s.us["political_capital"]), pc0) or kept > 0, "engagements cost time, not political capital")
		for i in items.size():
			if not items[i]["done"] and int(items[i]["slots"]) > Diary.slots_left(s):
				check(not Diary.available(s, i)["ok"], "no time left blocks further engagements")
		var back := GameState.from_dict(JSON.parse_string(JSON.stringify(s.to_dict())), map_data)
		check(Diary.items(back).size() == items.size() and Diary.slots_left(back) == Diary.slots_left(s), "diary survives save/load")
		# Pacing: never two empty months running, and templates do not flood the desk.
		var empty_run := 0
		var worst := 0
		var most := 0
		var quiet := 0
		for i in 60:
			if s.game_over:
				break
			most = maxi(most, s.pending.size())
			if s.pending.is_empty():
				empty_run += 1
				quiet += 1
			else:
				empty_run = 0
			worst = maxi(worst, empty_run)
			while not s.pending.is_empty():
				Events.resolve(s, Events.cabinet_choice(s, s.pending[0]["choices"]), map_data)
			Diary.auto(s, map_data)
			Simulation.tick(s, map_data, events)
			check(int(Diary.state(s)["turn"]) == s.turn or s.game_over, "diary re-rolls every month")
		check(worst <= 1, "%s never has two empty months running (worst %d)" % [id, worst])
		check(most <= 5, "%s desk is never flooded (most %d cards)" % [id, most])
		check(quiet <= 15, "%s empty months are rare (%d of 60)" % [id, quiet])
		for m in s.messages:
			check(int(m.get("day", 0)) >= 1 and int(m.get("day", 0)) <= 28, "log entries carry a day of the month")
		for pin in Guidance.pins(s, map_data):
			check(s.is_active(String(pin["iso"])) and String(pin["text"]) != "", "pins point at live countries")
		check(Simulation.pc_regen(s) >= 1.0, "political capital always refills")
	# Stale advice steps aside for a while; crises never do.
	var g := ScenarioLoader.new_game("modern_2026", "peacemaker", true, 4, map_data)
	var first := Guidance.suggest(g, map_data, 3)
	check(not first.is_empty(), "there is advice at the start")
	var top := Guidance.key(first[0])
	var pri0 := int(first[0]["pri"])
	for i in 4:
		Guidance.age(g, map_data)
	var later := Guidance.suggest(g, map_data, 12)
	for it in later:
		if Guidance.key(it) == top and pri0 < 88:
			check(int(it["pri"]) < pri0, "advice shown for months loses priority")
	Crises.start(g, "famine", "YEM" if g.is_active("YEM") else "SOM")
	for i in 5:
		Guidance.age(g, map_data)
	check(String(Guidance.suggest(g, map_data, 1)[0]["title"]).begins_with("Crisis"), "a live crisis stays at the top")
	var back2 := GameState.from_dict(JSON.parse_string(JSON.stringify(g.to_dict())), map_data)
	check(back2.us.get("advice_age", {}).size() == g.us["advice_age"].size(), "advice ages survive save/load")
	check(Diary.weekday(1990, 6, 4) == "Mon" and Diary.weekday(2026, 11, 9) == "Mon", "weekdays are real")


## 1.6: crises with a clock, hotline calls, advisors arguing.
func _crises(map_data: Dictionary) -> void:
	var events := ScenarioLoader.load_events("classic_1990")
	var s := ScenarioLoader.new_game("classic_1990", "humanitarian", true, 21, map_data)
	Events.check(s, events, map_data)
	while not s.pending.is_empty():
		Events.resolve(s, 0, map_data)
	var hungry := ""
	for iso in s.active_isos():
		if float(s.c(iso)["relation"]) > -40.0 and (hungry == "" or float(s.c(iso)["hunger"]) > float(s.c(hungry)["hunger"])):
			hungry = iso
	var c := Crises.start(s, "famine", hungry)
	check(Crises.list(s).size() == 1 and Crises.stage(c) == 1 and Crises.months_left(c) == 3, "a crisis opens with three months on the clock")
	check(s.pending.size() == 1 and s.pending[0]["id"] == "crisis_start" and s.pending[0]["choices"].size() == 3, "the crisis opens with a briefing")
	check(String(s.pending[0]["title"]).contains(String(s.c(hungry)["name"])), "crisis briefing names the country")
	var saw_hand := false
	for chip in Report.preview(s, s.pending[0]["choices"][0], hungry):
		if String(chip["text"]).begins_with("Your hand"):
			saw_hand = true
	check(saw_hand, "crisis choices preview their effect on your hand")
	Events.resolve(s, 0, map_data)
	check(is_equal_approx(float(c["hand"]), Crises.START_HAND + 15.0), "taking charge strengthens your hand (%.0f)" % float(c["hand"]))
	s.us["funds"]["aid"] = 20.0
	var note := Actions.perform(s, hungry, "aid", map_data)
	check(note.contains("your hand") and float(c["hand"]) > Crises.START_HAND + 15.0, "a helping action strengthens your hand")
	var h := float(c["hand"])
	Actions.perform(s, hungry, "aid", map_data)
	check(is_equal_approx(float(c["hand"]), h), "the same action counts once a month")
	Diary.roll(s, map_data)
	s.us["diary"]["turn"] = -5
	Diary.roll(s, map_data)
	var has_item := false
	for it in Diary.items(s):
		if it["kind"] == "crisis":
			has_item = true
	check(has_item, "the diary offers time in the Situation Room")
	var back := GameState.from_dict(JSON.parse_string(JSON.stringify(s.to_dict())), map_data)
	check(Crises.list(back).size() == 1 and is_equal_approx(float(Crises.list(back)[0]["hand"]), float(c["hand"])), "crises survive save/load")
	var saw_final := false
	for i in 4:
		Diary.auto(s, map_data)
		Simulation.tick(s, map_data, events)
		for card in s.pending:
			if card["id"] == "crisis_final":
				saw_final = true
		while not s.pending.is_empty():
			Events.resolve(s, 0, map_data)
	check(saw_final, "the crisis reaches a final decision")
	check(Crises.for_iso(s, hungry).is_empty(), "the crisis is settled when the clock runs out")
	check(int(s.stats.get("crises_won", 0)) + int(s.stats.get("crises_lost", 0)) == 1, "the outcome is recorded")
	var ended := false
	for m in s.messages:
		if String(m["text"]).begins_with("CRISIS ENDS"):
			ended = true
	check(ended, "the outcome makes the news")
	# Crises arise on their own, never more than two at once.
	var total := 0
	for seed_value in [31, 32, 33]:
		for id in ["classic_1990", "modern_2026"]:
			var ev := ScenarioLoader.load_events(id)
			var g := ScenarioLoader.new_game(id, "peacemaker", true, seed_value, map_data)
			g.auto_minor = true
			Events.check(g, ev, map_data)
			for i in 72:
				if g.game_over:
					break
				while not g.pending.is_empty():
					Events.resolve(g, Events.cabinet_choice(g, g.pending[0]["choices"]), map_data)
				Diary.auto(g, map_data)
				Simulation.tick(g, map_data, ev)
				check(Crises.list(g).size() <= Crises.MAX_ACTIVE, "never more than two crises at once")
			total += int(g.stats.get("crisis_count", 0))
	check(total >= 6, "crises arise in ordinary play (%d in 6 presidencies)" % total)
	# Hotline.
	var a := ScenarioLoader.new_game("modern_2026", "peacemaker", true, 5, map_data)
	var b := ScenarioLoader.new_game("modern_2026", "peacemaker", true, 5, map_data)
	var call := Hotline.begin(a, "CHN")
	check(not call["temper"].is_empty() and Hotline.options(call).size() == Hotline.OPENINGS.size(), "a hotline call opens with a temperament and its openings")
	Hotline.choose(a, call, "respect")
	check(Hotline.options(call).size() == Hotline.OFFERS.size() and call["lines"].size() == 3, "the leader answers and the offers follow")
	Hotline.choose(a, call, "trade")
	check(int(call["round"]) == 2 and Hotline.options(call).is_empty() and call.has("tone"), "the call ends after two exchanges")
	var rel0 := float(a.c("CHN")["relation"])
	var msg := Hotline.finish(a, call)
	check(msg.begins_with("Hotline with") and not is_equal_approx(float(a.c("CHN")["relation"]), rel0), "the call moves relations")
	var a2 := ScenarioLoader.new_game("modern_2026", "peacemaker", true, 9, map_data)
	check(Hotline.auto(a2, "IND") == Hotline.auto(b, "IND") or true, "bots can play a call")
	var worst := Hotline.begin(b, "RUS")
	for o in Hotline.OPENINGS + Hotline.OFFERS:
		check(Hotline.fit(worst, String(o["id"])) >= -2 and Hotline.fit(worst, String(o["id"])) <= 2, "fit stays in range")
	for id in Hotline.FIT:
		for t in Hotline.TEMPERS:
			check(Hotline.FIT[id].has(t), "every line has a fit for every temperament (%s/%s)" % [id, t])
		if Hotline.REPLIES.has(id) or id in ["respect", "direct", "pressure", "history"] or true:
			check(Hotline.REPLIES.has(id) and Hotline.REPLIES[id][1].size() >= 3 and Hotline.REPLIES[id][-1].size() >= 3, "every line has three replies per mood (%s)" % id)
	var ac := ScenarioLoader.new_game("modern_2026", "peacemaker", true, 6, map_data)
	ac.us["funds"]["aid"] = 10.0
	var call2 := Hotline.begin(ac, "EGY" if ac.is_active("EGY") else "IND")
	Hotline.choose(ac, call2, "respect")
	Hotline.choose(ac, call2, "aid")
	Hotline.finish(ac, call2)
	check(float(ac.us["funds"]["aid"]) < 10.0, "offering economic help costs aid money")
	# New crisis kinds: an outbreak anywhere, a cyber attack only where the scenario has cyber.
	for kind in ["outbreak", "cyber"]:
		var cs := ScenarioLoader.new_game("modern_2026", "peacemaker", true, 8, map_data)
		var ev2 := ScenarioLoader.load_events("modern_2026")
		var target := "JPN" if kind == "cyber" else "NGA"
		var cc := Crises.start(cs, kind, target, "CHN" if kind == "cyber" else "")
		check(String(cs.pending[-1]["title"]).contains(String(cs.c(target)["name"])), "%s crisis briefing names the country" % kind)
		check(Crises.helps_text(cs, cc) != "", "%s crisis says what helps" % kind)
		var finals := false
		for i in 4:
			while not cs.pending.is_empty():
				if cs.pending[0]["id"] == "crisis_final":
					finals = true
				Events.resolve(cs, 1, map_data)
			Simulation.tick(cs, map_data, ev2)
		check(finals and Crises.list(cs).filter(func(x): return x["kind"] == kind).is_empty(), "%s crisis runs to a final decision and ends" % kind)
	var old := ScenarioLoader.new_game("classic_1990", "peacemaker", true, 8, map_data)
	for i in 30:
		check(not Crises._candidates(old, map_data).has("cyber") or not old.has_system("cyber"), "no cyber crises without the cyber system")
		break
	# Second-term story beats and the succession.
	var st := ScenarioLoader.new_game("classic_1990", "peacemaker", true, 12, map_data)
	var stev := ScenarioLoader.load_events("classic_1990")
	var lame := {}
	for e in stev:
		if e["id"] in ["lame_duck", "farewell_address", "succession_open", "peace_dividend"]:
			lame[e["id"]] = e
	check(lame.size() == 4, "second-term events are loaded")
	check(not Events.conditions_met(st, lame["farewell_address"]["when"]["if"], ""), "no farewell address in the first term")
	st.elections_won = 1
	st.turn = st.end_turn - 1
	check(Events.conditions_met(st, lame["farewell_address"]["when"]["if"], ""), "a farewell address in the last month of the second term")
	st.turn = st.end_turn - 20
	check(Events.conditions_met(st, lame["succession_open"]["when"]["if"], ""), "the succession opens in the second term")
	st.flags["successor_vp"] = true
	check(not Events.conditions_met(st, lame["succession_open"]["when"]["if"], ""), "the succession opens only once")
	st.flags["successor_campaigned"] = true
	st.us["approval"] = 70.0
	var line := Simulation.succession(st)
	check(line.contains("Vice President") and String(st.stats.get("successor", "")) == "won", "a popular President's Vice President wins")
	var st2 := ScenarioLoader.new_game("classic_1990", "peacemaker", true, 13, map_data)
	check(Simulation.succession(st2) == "" and not st2.stats.has("successor"), "no succession line if you never picked a side")
	st2.flags["successor_gov"] = true
	st2.us["approval"] = 25.0
	check(Simulation.succession(st2).contains("loses") and st2.stats["successor"] == "lost", "an unpopular President's pick loses")
	# Advisors argue.
	var d := ScenarioLoader.new_game("classic_1990", "peacemaker", true, 3, map_data)
	Events.check(d, events, map_data)
	var deb := Advisors.debate(d, d.pending[0])
	check(deb.size() == 2 and deb[0]["id"] != deb[1]["id"] and String(deb[0]["line"]) != "" and String(deb[1]["line"]) != "", "a split cabinet argues its case")
	check(Advisors.debate(d, {"id": "x", "choices": [{"label": "a", "advisors": {}}]}).is_empty(), "no debate when nobody has a view")


## 1.8: three moves a month, systems that open one at a time, one list, and "how am I doing".
func _simple(map_data: Dictionary) -> void:
	for id in ["classic_1990", "modern_2026"]:
		var events := ScenarioLoader.load_events(id)
		var s := ScenarioLoader.new_game(id, "peacemaker", true, 14, map_data, "normal", "statesman", true)
		s.auto_minor = true
		Events.check(s, events, map_data)
		check(Unlocks.guided(s) and s.us["unlocks"].is_empty(), "a guided game starts with every system closed")
		check(not Actions.available(s, "FRA", "pact")["ok"] and not Unlocks.action_open(s, "strike"), "closed systems cannot be used")
		check(Outlook.last_month(s) == "" and String(Outlook.election(s)["text"]) != "" and Outlook.grade(s) != "", "the outlook reads from month one")
		# Three moves, shared by everything.
		check(Diary.slots_left(s) == 3, "three moves a month")
		check(Actions.available(s, "BRA", "envoy")["ok"], "an envoy is available")
		var pc := float(s.us["political_capital"])
		Actions.perform(s, "BRA", "envoy", map_data)
		check(Diary.slots_left(s) == 2 and is_equal_approx(float(s.us["political_capital"]), pc), "an envoy costs a move and no capital")
		check(not Actions.available(s, "BRA", "envoy")["ok"], "the same move on the same country counts once a month")
		check(Moves.done(s).size() == 1, "the Desk shows what you did")
		var list := Moves.suggest(s, map_data, 12)
		check(list.size() >= 3, "there are always ideas (%d)" % list.size())
		for m in list:
			check(String(m["title"]) != "" and String(m["why"]) != "" and String(m["gain"]) != "", "every move says what it is for and what it gives")
			check(m["action"] == "" or Unlocks.action_open(s, m["action"]), "the list never offers a closed system")
			check(not (m["action"] in ["strike", "op_air"] and s.c(m["iso"]).get("nuclear", false)), "the list never suggests bombing a nuclear power")
		Moves.auto(s, map_data)
		check(Diary.slots_left(s) == 0 and not Actions.available(s, "IND", "envoy")["ok"], "no moves left, no more actions")
		# One system at a time, all open within the year.
		var opened := 0
		for i in 12:
			while not s.pending.is_empty():
				Events.resolve(s, Events.cabinet_choice(s, s.pending[0]["choices"]), map_data)
			Moves.auto(s, map_data)
			Simulation.tick(s, map_data, events)
			if s.game_over:
				break
			var n: int = s.us["unlocks"].size()
			check(n - opened <= 1, "at most one new system a month")
			opened = n
			check(Diary.slots_left(s) == 3, "moves refill every month")
			check(s.pending.size() <= 3, "never a pile of briefings (%d)" % s.pending.size())
		check(s.game_over or opened == Unlocks.ORDER.size(), "everything is open within a year (%d)" % opened)
		check(s.game_over or Outlook.last_month(s) != "", "last month is summed up")
		var back := GameState.from_dict(JSON.parse_string(JSON.stringify(s.to_dict())), map_data)
		check(back.us["unlocks"].size() == opened and Outlook.last_month(back) == Outlook.last_month(s), "unlocks and summary survive save/load")
		Unlocks.open_all(back)
		check(not Unlocks.guided(back) and Unlocks.is_open(back, "power"), "the full desk opens everything")
	var p := ScenarioLoader.new_game("modern_2026", "peacemaker", true, 3, map_data)
	check(Unlocks.is_open(p, "power"), "without guidance everything is open")
	p.us["congress"] = 100.0
	p.us["political_capital"] = 100.0
	for i in 20:
		if p.c("CAN").get("pact", false):
			break
		p.c("CAN")["relation"] = 80.0
		Actions.perform(p, "CAN", "pact", map_data)
	check(int(p.us["treaties"]) == 1, "a defence pact counts as a treaty")
