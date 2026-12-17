extends SceneTree
## How often crises end well for three kinds of President:
##   worker   takes charge, spends diary time on every crisis and takes the helping actions
##   diary    takes charge and spends diary time, but takes no helping actions
##   idle     waits at every step and never works the crisis
## godot --headless --path . -s tests/crisis_tune.gd -- [seeds]

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var seeds := int(args[0]) if args.size() > 0 else 12
	var map_data := ScenarioLoader.load_map()
	for style in ["worker", "diary", "idle"]:
		var won := 0
		var total := 0
		for scen in ["classic_1990", "modern_2026"]:
			var events := ScenarioLoader.load_events(scen)
			for sd in seeds:
				var s := ScenarioLoader.new_game(scen, "peacemaker", true, 500 + sd, map_data)
				s.auto_minor = true
				Events.check(s, events, map_data)
				while not s.game_over and s.turn < 72:
					while not s.pending.is_empty():
						var card: Dictionary = s.pending[0]
						var pick := Events.cabinet_choice(s, card["choices"])
						if String(card["id"]).begins_with("crisis"):
							pick = card["choices"].size() - 1 if style == "idle" else (0 if String(card["id"]) == "crisis_start" else Events.cabinet_choice(s, card["choices"]))
						Events.resolve(s, pick, map_data)
					if style != "idle":
						var its := Diary.items(s)
						for i in its.size():
							if its[i]["kind"] == "crisis" and Diary.available(s, i)["ok"]:
								Diary.attend(s, i, map_data)
					if style == "worker":
						for c in Crises.list(s):
							for k in 3:
								var help := Crises.best_help(s, c)
								if help.is_empty():
									break
								Actions.perform(s, help[0], help[1], map_data)
					if style != "idle":
						Diary.auto(s, map_data)
					Simulation.tick(s, map_data, events)
				won += int(s.stats.get("crises_won", 0))
				total += int(s.stats.get("crises_won", 0)) + int(s.stats.get("crises_lost", 0))
		print("%-7s crises %d, ended well %.0f%%" % [style, total, 100.0 * won / maxf(total, 1)])
	quit()
