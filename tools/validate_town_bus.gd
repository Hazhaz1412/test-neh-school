extends SceneTree
# Tuyến 01 (town_bus.gd): two buses looping the wide roads, keeping to the road, stopping at every
# stop, braking for Peter in their lane, and taking him from one stop to the next for 1$.
# The player's own save is put back afterwards.
# godot --headless --path . --fixed-fps 60 --script tools/validate_town_bus.gd
const Progress := preload("res://scripts/game_progress.gd")
const Gear := preload("res://scripts/night_gear.gd")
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

func run() -> void:
	var had_save := FileAccess.file_exists(Gear.PATH)
	var saved_bytes := FileAccess.get_file_as_bytes(Gear.PATH) if had_save else PackedByteArray()
	var fresh := Gear.fresh()
	fresh.money = 10
	Gear.write(fresh)
	var town: Node3D = load("res://scenes/town.tscn").instantiate()
	root.add_child(town)
	current_scene = town
	await frames(30)
	var line: Node3D = town.bus_line
	check(line != null and line.buses.size() == 2, "Two buses on Tuyến 01")
	check(line.stops.size() == line.STOPS.size() and line.stops.size() >= 8, "%d stops" % line.stops.size())
	check(line.length > 700.0, "The loop is %d m" % int(line.length))
	# On the wide roads only, never an alley.
	var off_road := 0
	for k in range(0, line.loop.size(), 2):
		var p: Vector2 = line.loop[k]
		var inside := false
		for road_name in line.LOOP:
			var road: Dictionary = town.plan.road_named(road_name)
			if road.path[town.plan._closest_index(road, p)].distance_to(p) < road.width * 0.5:
				inside = true
				break
		if not inside:
			off_road += 1
	check(off_road == 0, "The loop stays on its roads (%d points off)" % off_road)
	var sharp := 0.0
	for k in range(0, line.loop.size() - 1):
		sharp = maxf(sharp, absf(line.heading(line.along[k]).angle_to(line.heading(line.along[k] + 2.0))))
	check(sharp < 0.5, "No kinks in the loop (worst %.2f rad per 2 m)" % sharp)
	# Stops: each beside the road on the bus's right, a sign to interact with.
	var beside := true
	for stop in line.stops:
		var road_at: Vector2 = line.point(stop.at)
		var right: Vector2 = Vector2(-line.heading(stop.at).y, line.heading(stop.at).x)
		var to_sign: Vector2 = Vector2(stop.sign.x, stop.sign.z) - road_at
		if to_sign.dot(right) < 1.0 or to_sign.length() > 7.0:
			beside = false
		if not town.interactions.has(stop.entry):
			beside = false
	check(beside, "Every stop stands on the kerb to the bus's right")
	# Driving: let them run a while; they move and stop at stops.
	town.player.global_position = Vector3(-200, 1, -140)
	var start: Array = [line.buses[0].at, line.buses[1].at]
	var arrivals := 0
	var last: Array = [line.buses[0].here, line.buses[1].here]
	var top := 0.0
	for f in range(60 * 70):
		await physics_frame
		for i in range(2):
			top = maxf(top, line.buses[i].speed)
			if line.buses[i].here >= 0 and line.buses[i].here != last[i]:
				arrivals += 1
			last[i] = line.buses[i].here
	check(line.buses[0].at != start[0] and line.buses[1].at != start[1], "Both buses moved")
	check(arrivals >= 4, "They pulled in at stops (%d arrivals in 70 s)" % arrivals)
	check(top > 6.0 and top <= line.CRUISE + 0.01, "Top speed %.1f m/s" % top)
	var gap := fposmod(line.buses[1].at - line.buses[0].at, line.length)
	check(gap > 40.0 and gap < line.length - 40.0, "The two keep apart (%d m)" % int(gap))
	# Braking for Peter standing in the lane.
	var bus: Dictionary = line.buses[0]
	while bus.wait > 0.0:
		await physics_frame
	for f in range(60 * 4):
		await physics_frame
	var ahead: Vector2 = line.point(bus.at + line.half_length + 9.0)
	town.player.global_position = Vector3(ahead.x, town.plan.ground(ahead) + 0.1, ahead.y)
	town.player.velocity = Vector3.ZERO
	for f in range(60 * 6):
		await physics_frame
		town.player.global_position = Vector3(ahead.x, town.plan.ground(ahead) + 0.1, ahead.y)
	var front: Vector2 = line.point(bus.at) + line.heading(bus.at) * line.half_length
	check(bus.speed < 0.2 and front.distance_to(ahead) > 1.0, "The bus stops short of Peter (%.1f m)" % front.distance_to(ahead))
	town.player.global_position = Vector3(-200, 1, -140)
	for f in range(60 * 4):
		await physics_frame
	check(bus.speed > 0.5 or bus.wait > 0.0, "and goes on once he steps aside")
	# Waiting at a stop: the sign tells how long; E with no bus there doesn't board.
	var stop_index: int = (int(line.buses[1].next) + 1) % line.stops.size()
	var stop: Dictionary = line.stops[stop_index]
	town.player.global_position = stop.sign + Vector3(0, 0.1, 0)
	await frames(2)
	check(String(stop.entry.label).contains("xe tới sau"), "The stop shows the wait: %s" % stop.entry.label)
	line.board(stop_index)
	check(line.aboard < 0, "No bus there yet: no boarding")
	var waited := 0
	while line.bus_at(stop_index) < 0 and waited < 60 * 120:
		await physics_frame
		town.player.global_position = stop.sign + Vector3(0, 0.1, 0)
		waited += 1
	check(line.bus_at(stop_index) >= 0, "A bus pulled in at %s" % stop.name)
	check(String(stop.entry.label).begins_with("Lên xe buýt"), "and the stop offers to board")
	for f in range(60 * 12):
		await physics_frame
	check(line.bus_at(stop_index) >= 0, "It waits while Peter stands at the stop")
	var money := int(town.story.gear.money)
	var minutes: int = town.minutes
	line.board(stop_index)
	await frames(2)
	check(line.aboard >= 0 and not town.player.visible and not town.player.enabled, "Boarded: Peter is on the bus")
	check(int(town.story.gear.money) == money - line.FARE, "Paid the fare")
	check(town.get_viewport().get_camera_3d() == line.camera, "The camera rides behind the bus")
	check(String(town.hud.prompt.text).contains("trạm kế"), "The HUD names the next stop")
	var riding: Dictionary = line.buses[line.aboard]
	var target: int = (stop_index + 1) % line.stops.size()
	line.ring = true
	waited = 0
	var ride_minutes := 0.0
	while line.aboard >= 0 and waited < 60 * 120:
		await physics_frame
		waited += 1
		ride_minutes += 1.0 / 60.0 / town.job.seconds_per_minute()
	check(line.aboard < 0 and riding.here == target, "Rang the bell: off at %s" % line.stops[target].name)
	var feet := Vector2(town.player.global_position.x, town.player.global_position.z)
	var sign_at: Vector3 = line.stops[target].sign
	check(feet.distance_to(Vector2(sign_at.x, sign_at.z)) < 3.0 and town.player.visible and town.player.enabled, "Peter stands at the stop, free to walk")
	check(town.get_viewport().get_camera_3d() == town.player.camera, "His own camera is back")
	check(absf(town.minutes - minutes - ride_minutes) <= 1.0, "The clock ran on the bus (%d min for %.1f)" % [town.minutes - minutes, ride_minutes])
	check(town.traffic.blockers.size() == 6, "Traffic knows where the buses are")
	if had_save:
		var file := FileAccess.open(Gear.PATH, FileAccess.WRITE)
		file.store_buffer(saved_bytes)
		file.close()
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Gear.PATH))
	print("%d/%d checks passed" % [checks - failures, checks])
	quit(1 if failures > 0 else 0)
