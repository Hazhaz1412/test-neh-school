extends SceneTree
# Ngày 2 → Đêm 2 (night_brief.gd, night_phone.gd, cement_night.gd): what Peter bought comes in
# with him, the day's leads show under the night's hints, the group helps by phone as much as he
# shared at the meeting, and the night ends out of the gate with the photo. The save is put back.
# godot --headless --path . --fixed-fps 60 --script tools/validate_night2_link.gd
const Progress := preload("res://scripts/game_progress.gd")
const Gear := preload("res://scripts/night_gear.gd")
const Brief := preload("res://scripts/cement/night_brief.gd")
const OldPhoto := preload("res://scripts/cement/old_photo.gd")
var failures := 0
var checks := 0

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

func unread(night: Node) -> int:
	return int(night.phone.phone.tili.threads["nhom"].unread)

func run() -> void:
	var had_save := FileAccess.file_exists(Gear.PATH)
	var saved_bytes := FileAccess.get_file_as_bytes(Gear.PATH) if had_save else PackedByteArray()
	# The pieces on their own.
	var plain := Gear.fresh()
	check(Brief.support(plain) == "verified", "No share choice: the group watches the guard")
	plain.flags = {"group_kept_info": true}
	check(Brief.support(plain) == "none", "Kept back: no help")
	plain.flags = {"group_shared_all_info": true}
	check(Brief.support(plain) == "all", "Shared everything: help at every step")
	plain.bag = ["battery", "battery", "chalk", "medicine"]
	plain.camera = false
	check(Brief.loadout(plain) == ["torch", "battery", "battery", "chalk", "medicine", ""], "No camera: torch and four bought things, a slot free")
	plain.camera = true
	check(Brief.loadout(plain) == ["torch", "camera", "battery", "battery", "chalk", ""], "With the camera: one bought thing waits at home, a slot stays free")
	# The night, after a day that shared everything.
	var gear := Gear.fresh()
	gear.flags = {"group_shared_all_info": true}
	gear.notes = [{"id": "clue_club", "title": "Bảng kỷ niệm câu lạc bộ", "text": "", "verified": true}]
	gear.rumors = ["r4"]
	gear.bag = ["battery", "chalk", "medicine"]
	gear.skill = 1
	Gear.write(gear)
	set_meta("cement_night", true)
	var school: Node3D = load("res://scenes/school_runtime.tscn").instantiate()
	root.add_child(school)
	current_scene = school
	var night: Node = null
	for i in range(600):
		await physics_frame
		night = school.get("cement_night")
		if night != null and night.checkpoint.size() > 0:
			break
	check(night != null, "Đêm 2 started")
	var p: CharacterBody3D = school.player
	check(p.inventory == ["torch", "camera", "battery", "chalk", "medicine", ""], "Bought in town, in the bag tonight: %s" % str(p.inventory))
	check(night.clock_text() == "22:30", "The night starts at 22:30 (%s)" % night.clock_text())
	check(night.support == "all" and night.phone != null, "The group is on the phone")
	await create_timer(3.6).timeout
	check(unread(night) >= 1, "They text when Peter is in")
	check(night.DECOYS.has("decoy"), "Chalk bought in town works as a decoy")
	# Leads under the hints.
	night.state.photo = true
	night.state.retaken = true
	for diff in OldPhoto.DIFFS:
		night.state.found.append(diff.id)
		night.state.visited.append(diff.id)
	check(night.step() == 4 and night.hint_text().contains("ảnh CLB chụp trước nhà kho") and not night.hint_text().contains("ảnh CLB chụp trước nhà kho sau trường (chưa"), "Step 4: the club photo, checked")
	var before := unread(night)
	await frames(5)
	check(unread(night) > before, "Shared everything: a text for the new step")
	night.state.axe = true
	night.sync_axe()
	check(night.step() == 5 and night.hint_text().contains("không đi tuần phía sau (chưa xác minh)"), "Step 5: the rumour from work, unchecked")
	check(p.inventory.has("axe") and p.inventory.has("battery") and p.inventory.has("chalk") and p.inventory.has("medicine"), "The axe fits without pushing anything out")
	await frames(3)
	before = unread(night)
	night.guard.went_out.emit()
	await frames(2)
	check(unread(night) == before + 1, "The guard goes out: they say so")
	# The photo, then out of the gate.
	night.state.wall = true
	night.state.safe = true
	await frames(3)
	check(night.step() == 7 and night.goal() == "Mang tấm ảnh ra khỏi trường" and night.exit_item.visible, "With the photo: out through the gate")
	check(night._target().distance_to(night.EXIT_AT) < 1.5, "The marker points at the way out")
	p.inventory[p.inventory.find("battery")] = ""
	night.leave_school()
	await frames(200)
	check(night.ending.is_open(), "Out of the gate: the chapter ends")
	var after := Gear.read()
	check(after.bag == ["chalk", "medicine"] and after.flags.get("night2_done", false), "Unused things go back in the bag (%s), the night is marked done" % str(after.bag))
	# A day that kept things back: no help.
	gear = Gear.fresh()
	gear.flags = {"group_kept_info": true}
	Gear.write(gear)
	school.queue_free()
	await frames(3)
	school = load("res://scenes/school_runtime.tscn").instantiate()
	root.add_child(school)
	current_scene = school
	night = null
	for i in range(600):
		await physics_frame
		night = school.get("cement_night")
		if night != null and night.checkpoint.size() > 0:
			break
	await create_timer(3.6).timeout
	var said := unread(night)
	night.guard.went_out.emit()
	await frames(2)
	check(night.support == "none" and said == 1 and unread(night) == said, "Kept back: one text at the start, nothing about the guard")
	remove_meta("cement_night")
	if had_save:
		var file := FileAccess.open(Gear.PATH, FileAccess.WRITE)
		file.store_buffer(saved_bytes)
		file.close()
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Gear.PATH))
	print("%d/%d checks passed" % [checks - failures, checks])
	quit(1 if failures > 0 else 0)
