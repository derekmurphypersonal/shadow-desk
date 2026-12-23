class_name Moves
extends RefCounted
## The one list: what the President could do this month, best first. It merges the diary's
## engagements with the cabinet's advice, and says for each what it is for and what it gives.
## A move: {type: "diary" | "action" | "tab", index, iso, action, tab, icon, title, why, gain,
##          moves, pc, tip, score}. Pure reads of GameState. No UI code.

const VERBS := {"envoy": "Send an envoy to %s", "aid": "Send aid to %s", "trade": "Trade deal with %s", "peace": "Broker peace in %s",
	"sanction": "Sanction %s", "op_influence": "Charm offensive in %s", "op_aid": "Aid programme in %s", "arms": "Sell arms to %s",
	"deploy": "Send troops to %s", "op_support": "Back %s in its war", "strike": "Air strike on %s", "op_air": "Air campaign over %s",
	"op_invade": "Invade %s", "fund_opposition": "Fund the opposition in %s", "op_covert": "Covert campaign in %s", "coup": "Sponsor a coup in %s",
	"assassinate": "Eliminate the leader of %s", "cyber": "Cyber operation against %s", "pact": "Defence pact with %s"}
const GAINS := {"envoy": "Relations up", "aid": "Less hunger, better relations", "trade": "Both economies grow", "peace": "Ends the war if it works",
	"sanction": "Hurts their economy", "op_influence": "Relations up every month", "op_aid": "Less hunger every month", "arms": "A stronger friend",
	"deploy": "Deters an attack", "op_support": "Helps them win", "strike": "Weakens their military", "op_air": "Weakens them every month",
	"op_invade": "Topples the regime", "fund_opposition": "Weakens the regime", "op_covert": "Weakens the regime every month", "coup": "A friendly government",
	"assassinate": "Chaos at the top", "cyber": "Weakens their military", "pact": "Deters attack for good"}
const DIARY := {   # kind: [why, gain]
	"envoy": ["A friendship worth building", "Relations up"], "hotline": ["A leader who matters", "Up to +8 relations, if you read them right"],
	"dinner": ["A friend worth keeping", "Relations +14"], "intel": ["You see them poorly", "Clear figures for six months"],
	"hill": ["Congress votes on your big moves", "Congress +4"], "townhall": ["Re-election", "Approval up"],
	"press": ["Re-election", "Less scandal, or a small gain"], "troops": ["Forces abroad", "Public mood up"],
	"advisor": ["They may resign", "Trust +8"], "review": ["Already running", "It does more this month"],
	"purse": ["Your funds are low", "Money for your leanest fund"], "un": ["World standing", "Standing +5"],
	"rest": ["Save up for something big", "Political capital +6"], "crisis": ["Crisis", "Better odds in the crisis"]}


static func suggest(s: GameState, map_data: Dictionary, limit: int = 5) -> Array:
	var out: Array = []
	if s == null or s.game_over:
		return out
	var goals := {}
	for m in s.mandates:
		if m.get("status", "") == "active" and String(m.get("iso", "")) != "":
			goals[String(m["iso"])] = String(m["title"])
	var items := Diary.items(s)
	for i in items.size():
		var it: Dictionary = items[i]
		if not Diary.available(s, i)["ok"]:
			continue
		var kind := String(it["kind"])
		var iso := String(it["iso"])
		var info: Array = DIARY.get(kind, ["", ""])
		var why := String(info[0])
		if kind == "crisis":
			var c := Crises.by_id(s, String(it.get("crisis", "")))
			if c.is_empty():
				continue
			why = "Crisis: %d month%s left" % [Crises.months_left(c), "" if Crises.months_left(c) == 1 else "s"]
		elif goals.has(iso):
			why = "Goal: %s" % goals[iso]
		out.append({"type": "diary", "index": i, "iso": iso, "action": "envoy" if kind == "envoy" else "", "tab": "", "icon": Diary.ICONS.get(kind, "score"),
			"title": String(it["title"]), "why": why, "gain": String(info[1]), "moves": int(it["slots"]), "pc": 0, "tip": String(it["text"]), "score": float(it["w"]) * 8.0})
	for g in Guidance.suggest(s, map_data, 12):
		var iso := String(g["iso"])
		var act := String(g["action"])
		if act != "" and iso != "":
			var check := Actions.available(s, iso, act)
			if not check["ok"]:
				continue
			var gain := String(GAINS.get(act, ""))
			if float(check["chance"]) >= 0.0:
				gain += " · %d%% chance" % int(check["chance"])
			if _why(g).begins_with("Crisis"):
				gain = "Better odds in the crisis"
			out.append({"type": "action", "index": -1, "iso": iso, "action": act, "tab": "", "icon": g["icon"],
				"title": String(VERBS.get(act, act + " %s")) % s.c(iso)["name"], "why": _why(g), "gain": gain,
				"moves": Actions.moves_of(act), "pc": Actions.pc_of(s, act), "tip": String(g["text"]), "score": float(g["pri"])})
		elif String(g["tab"]) == "budget":
			out.append({"type": "tab", "index": -1, "iso": "", "action": "", "tab": "budget", "icon": g["icon"],
				"title": String(g["title"]).trim_prefix("Mandate: ").capitalize() if String(g["title"]).begins_with("Mandate") else String(g["title"]),
				"why": _why(g), "gain": "Does not use a move", "moves": 0, "pc": 0, "tip": String(g["text"]), "score": float(g["pri"])})
	out.sort_custom(func(a, b): return float(a["score"]) > float(b["score"]))
	var seen := {}
	var final: Array = []
	for m in out:
		var k := "%s|%s" % [m["iso"], m["action"]] if m["action"] != "" else String(m["title"])
		if seen.has(k):
			continue
		seen[k] = true
		final.append(m)
	return final.slice(0, limit)


static func _why(g: Dictionary) -> String:
	if String(g.get("goal", "")) != "":
		return "Goal: %s" % g["goal"]
	var t := String(g["title"])
	if t.begins_with("Crisis: "):
		return t
	if t.begins_with("Help "):
		return "A friend is under attack"
	if t.begins_with("Keep "):
		return "A rival is courting them"
	if t.begins_with("Famine"):
		return "Going hungry"
	if String(g["tab"]) == "budget":
		return "Your approval"
	return "A friendship worth building"


## What you have done this month, oldest first: the result lines of your moves.
static func done(s: GameState) -> Array:
	var out: Array = []
	for m in s.messages:
		if int(m["turn"]) == s.turn and String(m["kind"]) in ["diary", "action"] and not String(m["text"]).begins_with("Decision on"):
			out.append(String(m["text"]))
	return out


## For bots and tests: take the best moves on the list until the month is full.
static func auto(s: GameState, map_data: Dictionary) -> int:
	var n := 0
	for guard in 8:
		if Diary.slots_left(s) <= 0 or s.game_over:
			break
		var acted := false
		for m in suggest(s, map_data, 12):
			if m["type"] == "diary":
				Diary.attend(s, int(m["index"]), map_data)
				acted = true
			elif m["type"] == "action":
				Actions.perform(s, String(m["iso"]), String(m["action"]), map_data)
				acted = true
			if acted:
				n += 1
				break
		if not acted:
			break
	return n
