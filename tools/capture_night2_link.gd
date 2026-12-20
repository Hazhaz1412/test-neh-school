extends SceneTree
# Look check for Ngày 2 → Đêm 2: the group's texts, a lead under the hint, the way out at the gate.
# godot --path . --script tools/capture_night2_link.gd --resolution 1600x900
# Writes docs/night2-link-*.png. The player's own save is put back afterwards.
const Gear := preload("res://scripts/night_gear.gd")
const OldPhoto := preload("res://scripts/cement/old_photo.gd")

func _initialize() -> void:
	preload("res://scripts/game_progress.gd").recording = false
	call_deferred("run")

func shot(title: String) -> void:
	for i in range(20): await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://docs/night2-link-%s.png" % title)

func run() -> void:
	var saved := FileAccess.get_file_as_bytes(Gear.PATH) if FileAccess.file_exists(Gear.PATH) else PackedByteArray()
	var gear := Gear.fresh()
	gear.flags = {"group_shared_all_info": true}
	gear.notes = [{"id": "clue_club", "title": "Bảng kỷ niệm câu lạc bộ", "text": "", "verified": true}]
	gear.bag = ["battery", "chalk"]
	Gear.write(gear)
	set_meta("cement_night", true)
	var school: Node3D = load("res://scenes/school_runtime.tscn").instantiate()
	root.add_child(school)
	current_scene = school
	await create_timer(4.2).timeout
	var night: Node = school.cement_night
	await shot("text")
	night.state.photo = true
	night.state.retaken = true
	for diff in OldPhoto.DIFFS:
		night.state.found.append(diff.id)
		night.state.visited.append(diff.id)
	await create_timer(1.5).timeout
	await shot("hint")
	night.phone.toggle()
	for i in range(300):
		await process_frame
		if night.phone.is_open() and not night.phone.phone.locked:
			break
	night.phone.phone.open_thread("nhom")
	await create_timer(1.0).timeout
	await shot("phone")
	night.phone.toggle()
	night.state.axe = true
	night.state.wall = true
	night.state.safe = true
	night.sync_axe()
	var p: CharacterBody3D = school.player
	p.global_position = night.EXIT_AT + Vector3(0, 0, -1.6)
	p.rotation.y = PI
	p.camera.rotation = Vector3(-0.05, 0, 0)
	await create_timer(1.5).timeout
	await shot("exit")
	var eye := Camera3D.new()
	school.add_child(eye)
	eye.make_current()
	eye.look_at_from_position(night.EXIT_AT + Vector3(-6, 7, -10), night.EXIT_AT)
	await create_timer(0.5).timeout
	await shot("exit-above")
	remove_meta("cement_night")
	if saved.is_empty():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Gear.PATH))
	else:
		var file := FileAccess.open(Gear.PATH, FileAccess.WRITE)
		file.store_buffer(saved)
		file.close()
	quit()
