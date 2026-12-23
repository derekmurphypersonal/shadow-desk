class_name Outlook
extends RefCounted
## "How am I doing?" in plain words: the next election, history's grade so far, and what last month
## did. Pure reads of GameState, apart from mark(), which the monthly tick calls. No UI code.


## Where approval will be on election day if nothing changes (it drifts 8% of the way each month).
static func projected(s: GameState, months: int) -> float:
	var target := Simulation.approval_target(s)
	return target + (float(s.us["approval"]) - target) * pow(0.92, float(months))


## {text, detail, tone}: tone is good, warn or bad.
static func election(s: GameState) -> Dictionary:
	if not s.elections_enabled or s.next_election_turn >= s.end_turn:
		var left := maxi(0, s.end_turn - s.turn)
		return {"text": "Your final term", "detail": "%d month%s left. History is watching now." % [left, "" if left == 1 else "s"], "tone": "neutral"}
	var m := s.next_election_turn - s.turn
	var vote := projected(s, m) + 3.0 - s.diff("challenger")
	var now := int(round(float(s.us["approval"])))
	var then := int(round(projected(s, m)))
	var drift := "Approval is %d%%" % now
	if absi(then - now) >= 2:
		drift += " and heading for %d%%" % then
	var detail := "Election in %d month%s. %s; %d%% is safe." % [m, "" if m == 1 else "s", drift, int(ceil(50.0 + s.diff("challenger")))]
	var down := String(forces(s)["down"])
	if vote >= 53.0:
		return {"text": "On course to win", "detail": detail, "tone": "good"}
	if down != "":
		detail += " Biggest drag: %s." % down
	if vote >= 47.0:
		return {"text": "Too close to call", "detail": detail, "tone": "warn"}
	return {"text": "On course to lose", "detail": detail, "tone": "bad"}


## The grade history would give if the presidency ended in good order today.
static func grade(s: GameState) -> String:
	if s.game_over:
		return s.grade()
	return GameState.grade_for(s.legacy_points() + 25.0)


## What is pushing approval, strongest first: {up: label, down: label} ("" if nothing matters).
static func forces(s: GameState) -> Dictionary:
	var out := {"up": "", "down": ""}
	var hi := 1.0
	var lo := -1.0
	for f in Simulation.approval_factors(s):
		var label := String(f[0]).split(" (")[0].to_lower()
		if f[0] == "Baseline" or f[0] == "Difficulty":
			continue
		if float(f[1]) > hi:
			hi = float(f[1])
			out["up"] = label
		elif float(f[1]) < lo:
			lo = float(f[1])
			out["down"] = label
	return out


## Close the books on the month: compare with the last mark, then set a new one.
static func mark(s: GameState) -> void:
	var goals := {}
	for m in s.mandates:
		goals[String(m["title"])] = Mandates.progress(s, m)
	var old: Dictionary = s.us.get("month_mark", {})
	if not old.is_empty():
		var moved: Array = []
		for t in goals:
			if old["goals"].has(t) and absf(float(goals[t]) - float(old["goals"][t])) >= 0.03:
				moved.append({"title": t, "from": float(old["goals"][t]), "to": float(goals[t])})
		s.us["last_month"] = {"approval_from": float(old["approval"]), "approval_to": float(s.us["approval"]), "goals": moved}
	s.us["month_mark"] = {"approval": float(s.us["approval"]), "goals": goals}


## Last month in one or two sentences, or "" in the first month.
static func last_month(s: GameState) -> String:
	var lm: Dictionary = s.us.get("last_month", {})
	if lm.is_empty():
		return ""
	var a := int(round(float(lm["approval_from"])))
	var b := int(round(float(lm["approval_to"])))
	var out := "Approval held at %d%%." % b if a == b else "Approval %s from %d%% to %d%%." % ["rose" if b > a else "fell", a, b]
	var f := forces(s)
	if b > a and f["up"] != "":
		out += " Biggest help: %s." % f["up"]
	for g in lm["goals"].slice(0, 2):
		out += " %s: %d%% → %d%%." % [g["title"], int(float(g["from"]) * 100.0), int(float(g["to"]) * 100.0)]
	return out
