extends SceneTree
# Quests in town: the "?" over heads (yellow: the main quest, blue: side quests), side quests from
# people in the street (side_quests.gd), the phone's Ghi chú listing what was taken on, and at most
# one quest followed on the main screen. The player's own save is put back afterwards.
# godot --headless --path . --fixed-fps 60 --script tools/validate_side_quests.gd
const Progress := preload("res://scripts/game_progress.gd")
const Gear := preload("res://scripts/night_gear.gd")
const Marker := preload("res://scripts/quest_marker.gd")
var failures := 0
var checks := 0
var saved_bytes := PackedByteArray()
var had_save := false

func _initialize() -> void:
	Progress.recording = false
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
	print(("PASS / " if ok else "FAIL / ") + label)

func frames(count: int) -> void:
	for i in range(count):
		await physics_frame

# Plays a conversation through, taking choice `index` at its end.
func talk(town: Node, index := 0) -> void:
	for i in range(600):
		if town.story.view != null:
			break
		await physics_frame
	for i in range(12):
		if town.story.view == null:
			break
		await frames(2)
		town.story.view.reveal()
		town.story.view.select_choice(index)
		await frames(2)

func mark_on(town: Node, body: Node3D) -> String:
	var marker: Node3D = town.markers.get(body)
	return "" if marker == null else marker.kind

func run() -> void:
	had_save = FileAccess.file_exists(Gear.PATH)
	if had_save:
		saved_bytes = FileAccess.get_file_as_bytes(Gear.PATH)
	var fresh := Gear.fresh()
	fresh.money = 10
	Gear.write(fresh)
	var town: Node3D = load("res://scenes/town.tscn").instantiate()
	root.add_child(town)
	current_scene = town
	await frames(30)
	var quests: Node = town.side_quests
	var people: Dictionary = town.story.people
	# The marks.
	check(quests != null and quests.state("letter") == -2, "Side quests are offered, none taken")
	check(mark_on(town, people.hoa) == "side" and mark_on(town, people.mai) == "side" and mark_on(town, quests.kid) == "side", "Cô Hoa, Chị Mai and Cô Năm wear a blue ?")
	var main_marked: Array = town.markers.keys().filter(func(b: Node3D) -> bool: return town.markers[b].kind == "main")
	check(main_marked.size() == 1 and main_marked[0].get("who") == "bayro", "The main quest's person (Bảy Rô) wears the yellow ?")
	check(mark_on(town, people.phuc) == "", "Anh Phúc, with nothing for the player, wears none")
	var marker: Node3D = town.markers[people.hoa]
	check(marker.global_position.y > people.hoa.global_position.y + 1.7, "The ? floats over the head (%.2f m)" % (marker.global_position.y - people.hoa.global_position.y))
	# Taking the letter.
	quests.act("letter")
	await talk(town, 0)
	await frames(3)
	check(quests.state("letter") == 0, "Took the letter from Cô Hoa")
	check(town.tracked == "sq_letter", "A quest just taken is the one followed")
	await frames(2)
	check(town.hud.goal.text.contains("Lá thư gửi nhầm") and not town.hud.goal.text.contains("Bảy Rô"), "The main screen shows only it: %s" % town.hud.goal.text.replace("\n", " / "))
	await frames(24)
	check(mark_on(town, people.hoa) == "" and mark_on(town, people.phuc) == "side", "The blue ? moved from Cô Hoa to Anh Phúc")
	# Ghi chú.
	town._fill_notes()
	var notes: Control = town.notes
	var ids: Array = notes.quests.map(func(q: Dictionary) -> String: return q.id)
	check(ids.has("story") and ids.has("sq_letter") and notes.quests.filter(func(q: Dictionary) -> bool: return q.id == "story")[0].kind == "main", "Ghi chú lists the main quest and the letter")
	check(notes.tracked == "sq_letter", "...with the letter followed")
	notes.track_requested.emit("story")
	await frames(2)
	check(town.tracked == "story" and town.hud.goal.text.contains("Bảy Rô"), "Following the main quest from Ghi chú puts it on screen instead")
	notes.track_requested.emit("")
	await frames(2)
	check(town.tracked == "" and town.hud.goal.text == "" and town.hud.targets.is_empty(), "Following nothing leaves the screen clear")
	town.cycle_quest()
	check(town.tracked == "story", "T picks a quest up again")
	# Delivering it.
	var money: int = int(town.story.gear.money)
	quests.act("letter")
	await talk(town, 0)
	await frames(3)
	check(quests.state("letter") == quests.DONE and int(town.story.gear.money) == money + 5, "Gave Anh Phúc his letter: +5$")
	await frames(24)
	check(mark_on(town, people.phuc) == "", "...and his ? is gone")
	town._fill_notes()
	check(notes.done.any(func(q: Dictionary) -> bool: return q.id == "sq_letter") and not notes.quests.any(func(q: Dictionary) -> bool: return q.id == "sq_letter"), "Ghi chú moves it to Đã xong")
	# The keys: find, then bring back.
	quests.act("keys")
	await talk(town, 0)
	await frames(24)
	var item: Node3D = quests.items.get("keys")
	check(quests.state("keys") == 0 and item != null and item.visible and mark_on(town, item) == "side", "Took Cô Năm's errand: the keys lie by the market, marked")
	quests.act("keys")
	await frames(24)
	check(quests.state("keys") == 1 and not item.visible and mark_on(town, quests.kid) == "side", "Picked them up: back to Cô Năm")
	money = int(town.story.gear.money)
	quests.act("keys")
	await talk(town, 0)
	await frames(3)
	check(quests.state("keys") == quests.DONE and int(town.story.gear.money) == money + 4, "Gave them back: +4$")
	# Saying no for now keeps it on offer.
	quests.act("bananas")
	await talk(town, 1)
	await frames(24)
	check(quests.state("bananas") == -2 and mark_on(town, people.mai) == "side", "'Để sau' leaves Chị Mai's errand on offer")
	check(Gear.read().get("side_quests", {}).get("letter") == quests.DONE, "Progress is saved")
	if had_save:
		var file := FileAccess.open(Gear.PATH, FileAccess.WRITE)
		file.store_buffer(saved_bytes)
		file.close()
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Gear.PATH))
	print("%d/%d checks passed" % [checks - failures, checks])
	quit(1 if failures > 0 else 0)
