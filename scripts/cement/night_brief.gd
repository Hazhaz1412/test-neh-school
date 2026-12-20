extends RefCounted
# What Ngày 2 hands to Đêm 2 (cement_night.gd):
# - the bag: what was bought in town in the evening (pin, sơ cứu, phấn) comes in with Peter;
# - leads: notes and rumours from the day that speak to one of tonight's steps, shown with its hint;
# - the group's help by phone, from how Peter shared at the 20:30 meeting (school_evening._share):
#   everything -> "all" (they text at every step), only what was checked -> "verified" (they watch
#   the guard from outside and say when he goes out or comes in), kept back -> "none".
const Gear := preload("res://scripts/night_gear.gd")
const State := preload("res://scripts/day/day_state.gd")
# Bought in town and of use tonight; the axe and the cans are found in the school.
const CARRIED := ["battery", "medicine", "chalk"]
# One slot always stays free for the axe (cement_night.AXE_SLOT).
const SLOTS := 6
# A note id, or a rumour id heard at work (gear.rumors), and the step of the night it speaks to
# (cement_night.STEPS). The text is the lead in a few words, from data/school_day.json.
const LEADS := [
	{"step": 3, "note": "rumor_r3", "rumor": "r3", "text": "trước năm 2010 trường có dãy phòng cũ bị xây bít"},
	{"step": 4, "note": "clue_club", "text": "ảnh CLB chụp trước nhà kho sau trường"},
	{"step": 4, "note": "rumor_r5", "rumor": "r5", "text": "cô căn-tin dặn đừng ra kho sau trường"},
	{"step": 5, "note": "rumor_r4", "rumor": "r4", "text": "bảo vệ từng được dặn không đi tuần phía sau"},
]

static func support(gear: Dictionary) -> String:
	if State.has(gear, "group_shared_all_info"):
		return "all"
	if State.has(gear, "group_kept_info"):
		return "none"
	return "verified"

# The leads Peter has: [{step, text, verified}].
static func leads(gear: Dictionary) -> Array:
	var found: Array = []
	var notes: Array = gear.get("notes", [])
	var heard: Array = gear.get("rumors", [])
	for lead in LEADS:
		var verified := false
		var known := false
		for entry in notes:
			if entry.get("id", "") == lead.note:
				known = true
				verified = bool(entry.get("verified", false))
		if not known and lead.has("rumor") and heard.has(lead.rumor):
			known = true
		if known:
			found.append({"step": lead.step, "text": lead.text, "verified": verified})
	return found

# The line under a step's hint: what the day turned up about it, "" if nothing.
static func lead_line(found: Array, step: int) -> String:
	var parts: PackedStringArray = []
	for lead in found:
		if lead.step == step:
			parts.append(lead.text + ("" if lead.verified else " (chưa xác minh)"))
	return "" if parts.is_empty() else "Ghi chú ban ngày: " + "; ".join(parts)

# Night 2's six slots: the torch, the camera if Peter still has it, then what he bought.
static func loadout(gear: Dictionary) -> Array:
	var slots: Array = ["torch"]
	if gear.get("camera", true):
		slots.append("camera")
	for kind in gear.get("bag", []):
		if kind in CARRIED and slots.size() < SLOTS - 1:
			slots.append(kind)
	while slots.size() < SLOTS:
		slots.append("")
	return slots

# The night is over: what is left of the bought things goes back in the bag for later.
static func carry_home(gear: Dictionary, inventory: Array) -> void:
	var kept: Array = gear.get("bag", []).filter(func(kind: String) -> bool: return not kind in CARRIED)
	for kind in inventory:
		if kind in CARRIED and kept.size() < Gear.BAG_ROOM:
			kept.append(kind)
	gear.bag = kept
	State.mark(gear, "night2_done")
	Gear.write(gear)
