extends SceneTree
# Look check for Tuyến 01 (town_bus.gd): a stop with its bus pulled in, riding it, the paper map.
# godot --path . --script tools/capture_town_bus.gd --resolution 1600x900
# Writes docs/bus-*.png. The player's own save is put back afterwards.
const Gear := preload("res://scripts/night_gear.gd")
var town: Node3D

func _initialize() -> void:
	preload("res://scripts/game_progress.gd").recording = false
	call_deferred("run")

func shot(title: String) -> void:
	for i in range(20): await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://docs/bus-%s.png" % title)

func run() -> void:
	var saved := FileAccess.get_file_as_bytes(Gear.PATH) if FileAccess.file_exists(Gear.PATH) else PackedByteArray()
	var fresh := Gear.fresh()
	fresh.money = 10
	Gear.write(fresh)
	town = load("res://scenes/town.tscn").instantiate()
	root.add_child(town)
	current_scene = town
	await create_timer(4.0).timeout
	var line: Node3D = town.bus_line
	# Wait for bus 0 to pull in somewhere.
	while line.buses[0].here < 0 or line.buses[0].wait < 6.0:
		await physics_frame
	# Stand at the stop where bus 0 is waiting, looking back along the road at it.
	var stop_index: int = line.buses[0].here
	var stop: Dictionary = line.stops[stop_index]
	var bus: Node3D = line.buses[0].node
	var forward: Vector2 = line.heading(stop.at)
	var right := Vector3(-forward.y, 0, forward.x)
	var eye: Vector3 = stop.sign + Vector3(forward.x, 0, forward.y) * 11.0 - right * 2.5 + Vector3(0, 1.7, 0)
	town.player.global_position = stop.sign
	var camera := Camera3D.new()
	town.add_child(camera)
	camera.far = 400.0
	camera.make_current()
	camera.look_at_from_position(eye, (bus.global_position + stop.sign) * 0.5 + Vector3(0, 1.4, 0))
	await shot("stop")
	var pole: Vector3 = stop.sign + Vector3(0, 2.2, 0)
	camera.look_at_from_position(pole - right * 2.6 + Vector3(forward.x, 0, forward.y) * 0.8, pole + Vector3(0, 0.1, 0))
	await shot("sign")
	# On board.
	line.board(stop_index)
	await create_timer(9.0).timeout
	await shot("ride")
	town.hud.map_open = true
	await shot("map")
	if saved.is_empty():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Gear.PATH))
	else:
		var file := FileAccess.open(Gear.PATH, FileAccess.WRITE)
		file.store_buffer(saved)
		file.close()
	quit()
