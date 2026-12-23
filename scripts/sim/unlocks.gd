class_name Unlocks
extends RefCounted
## A guided presidency starts small and opens one system at a time over the first year.
## s.us["unlocks"] lists the open systems; when it is missing (the "full desk", bots, old saves)
## everything is open. The rules underneath are the same either way: a closed system is one the
## player is not yet asked to run. No UI code.

const ORDER := ["capital", "operations", "military", "budget", "covert", "alliances", "power"]
const MONTHS := [1, 2, 3, 5, 7, 9, 11]      # turn by which the nth system opens
const SYSTEMS := {
	"capital": {"name": "Political capital", "icon": "pc",
		"text": "The favours you can call in. Most moves need none; big ones, like brokering peace, do. It refills every month, faster when you are popular.",
		"actions": ["peace", "sanction"]},
	"operations": {"name": "Ongoing programmes", "icon": "diplomacy",
		"text": "Start a charm offensive or an aid programme once and it works every month until you stop it.",
		"actions": ["op_influence", "op_aid"]},
	"military": {"name": "The military", "icon": "military",
		"text": "You can sell arms, station troops to protect a friend, back a country at war, or order a strike. Congress may have to agree.",
		"actions": ["arms", "deploy", "op_support", "strike"]},
	"budget": {"name": "The budget", "icon": "deficit",
		"text": "The new Budget tab sets what you spend. Spending at home wins voters; a big deficit loses them. Changing it does not use a move.",
		"actions": []},
	"covert": {"name": "The CIA", "icon": "covert",
		"text": "Quiet ways to weaken a hostile government. If the press finds out, scandal follows you home.",
		"actions": ["fund_opposition", "op_covert", "cyber"]},
	"alliances": {"name": "Alliances and your cabinet", "icon": "standing",
		"text": "Close friends can sign defence pacts. The new Cabinet tab shows how far each advisor trusts you; ignore one too long and they resign.",
		"actions": ["pact"]},
	"power": {"name": "Full command", "icon": "scandal",
		"text": "Everything is open: air campaigns, invasions, coups, and the darker powers of the presidency in the Oval Office tab.",
		"actions": ["op_air", "op_invade", "coup", "assassinate"]},
}


static func begin(s: GameState) -> void:
	s.us["unlocks"] = []
	s.us["unlock_new"] = ""


static func guided(s: GameState) -> bool:
	return s.us.has("unlocks")


static func is_open(s: GameState, id: String) -> bool:
	return not s.us.has("unlocks") or s.us["unlocks"].has(id)


static func action_open(s: GameState, action: String) -> bool:
	if not s.us.has("unlocks"):
		return true
	for id in ORDER:
		if SYSTEMS[id]["actions"].has(action):
			return s.us["unlocks"].has(id)
	return true


## The system that opened this month, or "".
static func fresh(s: GameState) -> String:
	return String(s.us.get("unlock_new", ""))


static func next_id(s: GameState) -> String:
	if not s.us.has("unlocks"):
		return ""
	var left: Array = ORDER.filter(func(id): return not s.us["unlocks"].has(id))
	if left.is_empty():
		return ""
	# The world can hurry things along: a friend at war brings the generals in early.
	if left.has("military") and not left.has("capital") and _friend_in_danger(s):
		return "military"
	return left[0]


static func months_to_next(s: GameState) -> int:
	if next_id(s) == "":
		return 0
	return maxi(1, int(MONTHS[s.us["unlocks"].size()]) - s.turn)


## Once a month, after the calendar advances: open at most one system.
static func monthly(s: GameState) -> void:
	if not s.us.has("unlocks"):
		return
	s.us["unlock_new"] = ""
	var id := next_id(s)
	if id != "" and s.turn >= int(MONTHS[s.us["unlocks"].size()]):
		s.us["unlocks"].append(id)
		s.us["unlock_new"] = id


static func open_all(s: GameState) -> void:
	s.us.erase("unlocks")
	s.us["unlock_new"] = ""


static func _friend_in_danger(s: GameState) -> bool:
	for w in s.wars:
		if float(s.c(w["b"]).get("relation", -100.0)) >= 30.0:
			return true
	for c in Crises.list(s):
		if c["kind"] == "standoff":
			return true
	return false
