extends SceneTree
# Look check for quests in town: the "?" over heads and the phone's Ghi chú.
# godot --path . --script tools/capture_side_quests.gd --resolution 1600x900
# Writes docs/quests-*.png. The player's own save is put back afterwards.
const Gear := preload("res://scripts/night_gear.gd")
var town: Node3D

func _initialize() -> void:
	preload("res://scripts/game_progress.gd").recording = false
	call_deferred("run")

func shot(title: String) -> void:
	for i in range(20): await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://docs/quests-%s.png" % title)

# A camera a few metres in front of someone, a little above eye height, looking at their head.
func face(camera: Camera3D, body: Node3D, distance := 6.0, side := 1.5) -> void:
	var ahead := body.global_transform.basis.z.normalized()
	var across := body.global_transform.basis.x.normalized()
	camera.make_current()
	var head := body.global_position + Vector3(0, 1.8, 0)
	camera.look_at_from_position(head + ahead * distance + across * side + Vector3(0, 0.4, 0), head)

func run() -> void:
	var saved := FileAccess.get_file_as_bytes(Gear.PATH) if FileAccess.file_exists(Gear.PATH) else PackedByteArray()
	Gear.write(Gear.fresh())
	town = load("res://scenes/town.tscn").instantiate()
	root.add_child(town)
	current_scene = town
	# Past the opening's fade.
	await create_timer(4.0).timeout
	var camera := Camera3D.new()
	town.add_child(camera)
	camera.far = 400.0
	camera.current = true
	var people: Dictionary = town.story.people
	face(camera, people.hoa)
	await shot("side")
	var baro: Node3D = town.markers.keys().filter(func(b: Node3D) -> bool: return town.markers[b].kind == "main")[0]
	face(camera, baro, 5.0, -1.0)
	await shot("main")
	face(camera, town.side_quests.kid, 5.0, 1.0)
	await shot("kid")
	# Take the letter, then look at Ghi chú.
	town.side_quests.act("letter")
	for i in range(30):
		await physics_frame
		if town.story.view != null:
			break
	town.story.view.reveal()
	town.story.view.select_choice(0)
	for i in range(20): await physics_frame
	face(camera, people.phuc, 6.0, 1.0)
	await shot("followed")
	town.player.camera.make_current()
	town.toggle_phone()
	for i in range(120): await process_frame
	town.phone.open_app("notes")
	for i in range(60): await process_frame
	await shot("notes")
	if saved.is_empty():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Gear.PATH))
	else:
		var file := FileAccess.open(Gear.PATH, FileAccess.WRITE)
		file.store_buffer(saved)
		file.close()
	quit()
